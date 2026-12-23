alter table public.stores add column created_at timestamptz not null default now();
alter table public.products add column category text not null default 'ทั่วไป';
alter table public.messages add column read_at timestamptz;
alter table public.store_reviews add column quality int check (quality between 1 and 5),
  add column service int check (service between 1 and 5), add column speed int check (speed between 1 and 5);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles on delete cascade,
  body text not null, created_at timestamptz not null default now(), read_at timestamptz);
create index on public.notifications (user_id, created_at desc);
create table public.review_reports (
  review_id uuid not null references public.store_reviews on delete cascade,
  reporter_id uuid not null default auth.uid() references public.profiles,
  reason text not null, primary key (review_id, reporter_id));
alter table public.notifications enable row level security;
alter table public.review_reports enable row level security;
create policy notes_read on public.notifications for select using (user_id = auth.uid());
create policy notes_update on public.notifications for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy reports_read on public.review_reports for select using (reporter_id = auth.uid());
create policy reports_add on public.review_reports for insert with check (reporter_id = auth.uid()
  and exists (select 1 from public.store_reviews r where r.id = review_id and public.owns_store(r.store_id)));

create function public.notify() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_table_name = 'messages' then
    insert into public.notifications(user_id, body)
      select case when new.sender_id = c.buyer_id then s.owner_id else c.buyer_id end, 'ข้อความใหม่จากแชท ' || s.name
      from public.conversations c join public.stores s on s.id = c.store_id where c.id = new.conversation_id;
  elsif tg_table_name = 'orders' then
    if tg_op = 'INSERT' then
      if not (select is_open from public.stores where id = new.store_id) then raise exception 'slot_unavailable'; end if;
      insert into public.notifications(user_id, body) select owner_id, 'มีออเดอร์ใหม่' from public.stores where id = new.store_id;
    elsif new.status <> old.status then
      insert into public.notifications(user_id, body) select new.buyer_id, name || ': ' ||
        case new.status when 'preparing' then 'กำลังเตรียมออเดอร์' when 'ready' then 'ออเดอร์พร้อมรับ'
          when 'completed' then 'รับสินค้าแล้ว' else 'ออเดอร์ถูกยกเลิก' end
        from public.stores where id = new.store_id;
    end if;
  elsif tg_table_name = 'products' then
    if tg_op = 'INSERT' then
      insert into public.notifications(user_id, body) select f.user_id, 'ร้านโปรดมีสินค้าใหม่: ' || new.name
        from public.favorite_stores f where f.store_id = new.store_id;
    elsif new.price < old.price then
      insert into public.notifications(user_id, body) select f.user_id, new.name || ' ลดเหลือ ' || new.price || ' บาท'
        from public.favorite_products f where f.product_id = new.id;
    end if;
  elsif new.is_open and not old.is_open then
    insert into public.notifications(user_id, body) select f.user_id, new.name || ' เปิดร้านแล้ว'
      from public.favorite_stores f where f.store_id = new.id;
  end if;
  return new;
end $$;
create trigger n_messages after insert on public.messages for each row execute function public.notify();
create trigger n_orders after insert or update on public.orders for each row execute function public.notify();
create trigger n_products after insert or update on public.products for each row execute function public.notify();
create trigger n_stores after update on public.stores for each row execute function public.notify();

create function public.mark_read(p_conversation uuid) returns void language sql security definer set search_path = '' as $$
  update public.messages m set read_at = now() from public.conversations c
  where m.conversation_id = p_conversation and c.id = m.conversation_id and m.read_at is null
    and m.sender_id <> auth.uid() and (c.buyer_id = auth.uid() or public.owns_store(c.store_id))
$$;

-- bought or favourited categories first, then best sellers (also the fallback for new users)
create function public.recommend() returns table (id uuid, name text, price numeric, store_id uuid, store_name text, sold int)
language sql stable security definer set search_path = '' as $$
  with liked as (
    select p.category from public.order_items i join public.orders o on o.id = i.order_id
      join public.products p on p.id = i.product_id where o.buyer_id = auth.uid() and o.status <> 'cancelled'
    union select p.category from public.favorite_products f join public.products p on p.id = f.product_id where f.user_id = auth.uid())
  select p.id, p.name, p.price, s.id, s.name,
    coalesce((select sum(i.quantity) from public.order_items i join public.orders o on o.id = i.order_id
      where i.product_id = p.id and o.status = 'completed'), 0)::int as sold
  from public.products p join public.stores s on s.id = p.store_id
  where p.is_active and p.stock > 0 and s.is_open
  order by (p.category in (select category from liked)) desc, sold desc limit 8
$$;

create function public.reschedule(p_order uuid, p_slot uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.pickup_slots; o public.orders;
begin
  select * into s from public.pickup_slots where id = p_slot for update;
  select * into o from public.orders where id = p_order for update;
  if not public.owns_store(o.store_id) or s.store_id is distinct from o.store_id or s.is_closed
     or s.starts_at < now() or o.status in ('completed','cancelled') then raise exception 'slot_unavailable'; end if;
  if (select count(*) from public.pickup_reservations where slot_id = p_slot and status <> 'cancelled' and order_id <> p_order) >= s.capacity
    then raise exception 'slot_full'; end if;
  update public.pickup_reservations set slot_id = p_slot,
    queue_no = (select coalesce(max(queue_no),0)+1 from public.pickup_reservations where slot_id = p_slot)
    where order_id = p_order and slot_id <> p_slot;
  if not found then return; end if;
  update public.pickup_qr_tokens set expires_at = s.ends_at + interval '24 hours' where order_id = p_order;
  insert into public.notifications(user_id, body) values (o.buyer_id, 'ร้านเลื่อนเวลารับ กรุณาตรวจสอบคิวใหม่');
end $$;
alter publication supabase_realtime add table public.notifications;
