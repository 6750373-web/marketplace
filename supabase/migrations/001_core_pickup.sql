-- Phase 1: core marketplace + pickup queue + pickup QR (new project)
create extension if not exists pgcrypto with schema extensions;

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  display_name text not null
);
create table public.stores (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles,
  name text not null,
  is_open boolean not null default true,
  prep_minutes int not null default 30 check (prep_minutes >= 0),
  cancel_cutoff_minutes int not null default 60 check (cancel_cutoff_minutes >= 0)
);
create table public.products (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores,
  name text not null,
  price numeric(12,2) not null check (price >= 0),
  stock int not null check (stock >= 0),
  is_active boolean not null default true
);
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores,
  buyer_id uuid not null references public.profiles,
  status text not null default 'pending'
    check (status in ('pending','preparing','ready','completed','cancelled')),
  payment_status text not null default 'unpaid' check (payment_status in ('unpaid','paid')),
  total numeric(12,2) not null default 0,
  picked_up_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.order_items (
  order_id uuid not null references public.orders on delete cascade,
  product_id uuid not null references public.products,
  quantity int not null check (quantity > 0),
  unit_price numeric(12,2) not null,
  primary key (order_id, product_id)
);
create table public.pickup_slots (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores,
  starts_at timestamptz not null,
  ends_at timestamptz not null check (ends_at > starts_at),
  capacity int not null check (capacity > 0),
  is_closed boolean not null default false,
  unique (store_id, starts_at)
);
create table public.pickup_reservations (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders on delete cascade,
  slot_id uuid not null references public.pickup_slots,
  queue_no int not null,
  status text not null default 'active' check (status in ('active','completed','cancelled')),
  unique (slot_id, queue_no)
);
create table public.pickup_qr_tokens (
  order_id uuid primary key references public.orders on delete cascade,
  token_hash text not null unique,
  expires_at timestamptz not null,
  used_at timestamptz,
  revoked_at timestamptz
);
create index on public.stores (owner_id);
create index on public.products (store_id);
create index on public.orders (buyer_id, created_at desc);
create index on public.orders (store_id, status);
create index on public.pickup_reservations (slot_id);

-- RLS: orders, reservations and tokens are written only through the functions below
alter table public.profiles enable row level security;
alter table public.stores enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.pickup_slots enable row level security;
alter table public.pickup_reservations enable row level security;
alter table public.pickup_qr_tokens enable row level security;

create function public.owns_store(p_store uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stores where id = p_store and owner_id = auth.uid())
$$;

create policy own_profile on public.profiles for all using (id = auth.uid()) with check (id = auth.uid());
create policy stores_read on public.stores for select using (true);
create policy stores_write on public.stores for all using (owner_id = auth.uid()) with check (owner_id = auth.uid());
create policy products_read on public.products for select using (is_active or public.owns_store(store_id));
create policy products_write on public.products for all using (public.owns_store(store_id)) with check (public.owns_store(store_id));
create policy orders_read on public.orders for select using (buyer_id = auth.uid() or public.owns_store(store_id));
create policy items_read on public.order_items for select using (exists (select 1 from public.orders o where o.id = order_id));
create policy slots_read on public.pickup_slots for select using (true);
create policy slots_write on public.pickup_slots for all using (public.owns_store(store_id)) with check (public.owns_store(store_id));
create policy reservations_read on public.pickup_reservations for select
  using (exists (select 1 from public.orders o where o.id = order_id));

-- Slot list for one Bangkok calendar day
create function public.get_slots(p_store uuid, p_date date)
returns table (slot_id uuid, starts_at timestamptz, ends_at timestamptz, booked int, capacity int, state text)
language sql stable security definer set search_path = '' as $$
  select s.id, s.starts_at, s.ends_at, count(r.id)::int, s.capacity,
    case when s.is_closed or s.starts_at < now() + make_interval(mins => st.prep_minutes) then 'closed'
         when count(r.id) >= s.capacity then 'full' else 'available' end
  from public.pickup_slots s
  join public.stores st on st.id = s.store_id
  left join public.pickup_reservations r on r.slot_id = s.id and r.status <> 'cancelled'
  where s.store_id = p_store and (s.starts_at at time zone 'Asia/Bangkok')::date = p_date
  group by s.id, st.prep_minutes order by s.starts_at
$$;

-- Order + stock + queue number in one transaction. p_items: [{"product_id":..,"quantity":..}]
create function public.place_order(p_slot uuid, p_items jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare s public.pickup_slots; v_order uuid; v_price numeric; v_total numeric := 0; i record;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  select * into s from public.pickup_slots where id = p_slot for update;  -- serializes bookings
  if not found or s.is_closed or s.starts_at < now() + (
       select make_interval(mins => prep_minutes) from public.stores where id = s.store_id)
    then raise exception 'slot_unavailable'; end if;
  if (select count(*) from public.pickup_reservations where slot_id = p_slot and status <> 'cancelled') >= s.capacity
    then raise exception 'slot_full'; end if;
  if coalesce(jsonb_array_length(p_items), 0) = 0 then raise exception 'empty_order'; end if;

  insert into public.orders (store_id, buyer_id) values (s.store_id, auth.uid()) returning id into v_order;
  for i in select product_id, sum(quantity)::int as quantity, min(quantity) as lowest
           from jsonb_to_recordset(p_items) as x(product_id uuid, quantity int)
           group by product_id order by product_id loop   -- fixed lock order avoids deadlocks
    if i.lowest is null or i.lowest <= 0 then raise exception 'invalid_quantity'; end if;
    update public.products set stock = stock - i.quantity
      where id = i.product_id and store_id = s.store_id and is_active and stock >= i.quantity
      returning price into v_price;
    if not found then raise exception 'product_unavailable'; end if;
    insert into public.order_items values (v_order, i.product_id, i.quantity, v_price);
    v_total := v_total + v_price * i.quantity;
  end loop;
  update public.orders set total = v_total where id = v_order;
  insert into public.pickup_reservations (order_id, slot_id, queue_no)
    select v_order, p_slot, coalesce(max(queue_no), 0) + 1 from public.pickup_reservations where slot_id = p_slot;
  return v_order;
end $$;

create function public.cancel_order(p_order uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.orders o
    join public.pickup_reservations r on r.order_id = o.id
    join public.pickup_slots s on s.id = r.slot_id
    join public.stores st on st.id = o.store_id
    where o.id = p_order and o.buyer_id = auth.uid() and o.status = 'pending' and o.payment_status = 'unpaid'
      and now() <= s.starts_at - make_interval(mins => st.cancel_cutoff_minutes)
    for update of o;
  if not found then raise exception 'cannot_cancel'; end if;
  update public.orders set status = 'cancelled' where id = p_order;
  update public.pickup_reservations set status = 'cancelled' where order_id = p_order;
  update public.pickup_qr_tokens set revoked_at = now() where order_id = p_order;
  update public.products p set stock = p.stock + i.quantity
    from public.order_items i where i.order_id = p_order and i.product_id = p.id;
end $$;

-- Seller: pending -> preparing -> ready, and record payment received
create function public.advance_order(p_order uuid, p_action text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.orders set
    status = case p_action when 'prepare' then 'preparing' when 'ready' then 'ready' else status end,
    payment_status = case p_action when 'paid' then 'paid' else payment_status end
  where id = p_order and public.owns_store(store_id)
    and ((p_action = 'prepare' and status = 'pending')
      or (p_action = 'ready' and status = 'preparing')
      or (p_action = 'paid' and status not in ('cancelled','completed')));
  if not found then raise exception 'invalid_action'; end if;
end $$;

-- Buyer: returns a new raw token for the QR; only the hash is stored, older QR stops working
create function public.issue_pickup_token(p_order uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_token text := encode(extensions.gen_random_bytes(32), 'hex'); v_expires timestamptz;
begin
  select s.ends_at + interval '24 hours' into v_expires
    from public.orders o
    join public.pickup_reservations r on r.order_id = o.id
    join public.pickup_slots s on s.id = r.slot_id
    where o.id = p_order and o.buyer_id = auth.uid() and o.status not in ('cancelled','completed');
  if not found then raise exception 'not_allowed'; end if;
  insert into public.pickup_qr_tokens (order_id, token_hash, expires_at)
    values (p_order, encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), v_expires)
    on conflict (order_id) do update set token_hash = excluded.token_hash, expires_at = excluded.expires_at, revoked_at = null;
  return v_token;
end $$;

-- Seller scan: same error for unknown token and another store's token
create function public.preview_pickup(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  select jsonb_build_object('order_id', o.id, 'buyer', p.display_name, 'status', o.status,
      'payment_status', o.payment_status, 'total', o.total, 'queue_no', r.queue_no,
      'used', t.used_at is not null, 'expired', t.expires_at < now(), 'revoked', t.revoked_at is not null,
      'items', (select jsonb_agg(jsonb_build_object('name', pr.name, 'quantity', i.quantity))
                from public.order_items i join public.products pr on pr.id = i.product_id where i.order_id = o.id))
    into result
    from public.pickup_qr_tokens t
    join public.orders o on o.id = t.order_id
    join public.profiles p on p.id = o.buyer_id
    join public.pickup_reservations r on r.order_id = o.id
    where t.token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and public.owns_store(o.store_id);
  if result is null then raise exception 'invalid_token'; end if;
  return result;
end $$;

create function public.confirm_pickup(p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare t public.pickup_qr_tokens; o public.orders;
begin
  select * into t from public.pickup_qr_tokens
    where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') for update;
  if not found then raise exception 'invalid_token'; end if;
  select * into o from public.orders where id = t.order_id for update;
  if not public.owns_store(o.store_id) then raise exception 'invalid_token'; end if;
  if t.used_at is not null then raise exception 'already_used'; end if;
  if t.revoked_at is not null or t.expires_at < now() then raise exception 'token_expired'; end if;
  if o.status <> 'ready' then raise exception 'not_ready'; end if;
  if o.payment_status <> 'paid' then raise exception 'not_paid'; end if;
  update public.pickup_qr_tokens set used_at = now() where order_id = o.id;
  update public.orders set status = 'completed', picked_up_at = now() where id = o.id;
  update public.pickup_reservations set status = 'completed' where order_id = o.id;
  return o.id;
end $$;

revoke execute on function public.place_order(uuid, jsonb), public.cancel_order(uuid), public.advance_order(uuid, text),
  public.issue_pickup_token(uuid), public.preview_pickup(text), public.confirm_pickup(text) from public, anon;
grant execute on function public.place_order(uuid, jsonb), public.cancel_order(uuid), public.advance_order(uuid, text),
  public.issue_pickup_token(uuid), public.preview_pickup(text), public.confirm_pickup(text) to authenticated;
