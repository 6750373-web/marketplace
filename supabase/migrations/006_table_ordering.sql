create table public.r_shop(id int primary key default 1 check(id=1), name text not null default 'ร้านของฉัน', banner text, pay_qr text,
  pass_hash text not null, fails int not null default 0, locked_until timestamptz);
insert into public.r_shop(pass_hash) values (extensions.crypt('1234', extensions.gen_salt('bf')));
create table public.r_sessions(token uuid primary key default gen_random_uuid(), expires timestamptz not null default now()+interval '12 hours');
create table public.r_items(id bigint generated always as identity primary key, name text not null, price numeric not null check(price>=0),
  category text not null default 'ของกิน', image text, active boolean not null default true);
create table public.r_tables(no int primary key, token uuid not null unique default gen_random_uuid());
create table public.r_orders(id bigint generated always as identity primary key, table_no int not null, items jsonb not null, total numeric not null,
  status text not null default 'waiting' check(status in ('waiting','cooking','served','cancelled')), paid boolean not null default false,
  pay_told boolean not null default false, created timestamptz not null default now());
-- no policies: the browser can reach these tables only through the functions below
alter table public.r_shop enable row level security; alter table public.r_sessions enable row level security;
alter table public.r_items enable row level security; alter table public.r_tables enable row level security; alter table public.r_orders enable row level security;

create function public.r_login(p_user text, p_pass text) returns uuid language plpgsql security definer set search_path='' as $$
declare s public.r_shop; t uuid;
begin
  select * into s from public.r_shop where id=1 for update;
  if s.locked_until > now() then return null; end if;
  if p_user='admin' and extensions.crypt(p_pass, s.pass_hash)=s.pass_hash then
    update public.r_shop set fails=0 where id=1;
    delete from public.r_sessions where expires<now();
    insert into public.r_sessions default values returning token into t; return t;
  end if;
  update public.r_shop set fails=(fails+1)%5, locked_until=case when fails>=4 then now()+interval '5 minutes' end where id=1;
  return null;
end $$;

create function public.r_table(p_table uuid, p_items jsonb default null, p_pay boolean default false) returns jsonb
language plpgsql security definer set search_path='' as $$
declare n int; l jsonb; s numeric;
begin
  select no into n from public.r_tables where token=p_table;
  if n is null then raise exception 'bad_table'; end if;
  if p_items is not null then
    if exists(select 1 from jsonb_to_recordset(p_items) x(id bigint, qty int)
        left join public.r_items i on i.id=x.id and i.active where i.id is null or x.qty is null or x.qty<1 or x.qty>50)
      then raise exception 'item_unavailable'; end if;
    select jsonb_agg(jsonb_build_object('name',i.name,'qty',x.qty,'price',i.price)), sum(i.price*x.qty) into l,s
      from jsonb_to_recordset(p_items) x(id bigint, qty int) join public.r_items i on i.id=x.id;
    if l is null then raise exception 'empty_order'; end if;
    insert into public.r_orders(table_no,items,total) values(n,l,s);
  end if;
  if p_pay then update public.r_orders set pay_told=true where table_no=n and not paid and status<>'cancelled'; end if;
  return (select jsonb_build_object('table',n,'name',name,'banner',banner,'pay_qr',pay_qr,
    'menu',coalesce((select jsonb_agg(to_jsonb(i) order by category,id) from public.r_items i where active),'[]'),
    'orders',coalesce((select jsonb_agg(to_jsonb(o) order by id) from public.r_orders o where table_no=n and not paid and status<>'cancelled'),'[]'))
    from public.r_shop where id=1);
end $$;

create function public.r_admin(p_token uuid, p_action text default 'state', d jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare ids bigint[];
begin
  if not exists(select 1 from public.r_sessions where token=p_token and expires>now()) then raise exception 'login_required'; end if;
  select coalesce(array_agg(v::bigint),'{}') into ids from jsonb_array_elements_text(coalesce(d->'ids','[]')) v;
  case p_action
    when 'shop' then update public.r_shop set name=coalesce(d->>'name',name), banner=coalesce(d->>'banner',banner), pay_qr=coalesce(d->>'pay_qr',pay_qr) where id=1;
    when 'add' then insert into public.r_items(name,price,category) select x.name,x.price,x.category from jsonb_to_recordset(d->'items') x(name text,price numeric,category text);
    when 'edit' then update public.r_items set price=coalesce((d->>'price')::numeric,price), category=coalesce(d->>'category',category),
        image=coalesce(d->>'image',image), active=coalesce((d->>'active')::boolean,active) where id=any(ids);
    when 'delete' then delete from public.r_items where id=any(ids);
    when 'tables' then
      if (d->>'n')::int not between 1 and 200 then raise exception 'bad_count'; end if;
      delete from public.r_tables where no>(d->>'n')::int;
      insert into public.r_tables(no) select generate_series(1,(d->>'n')::int) on conflict do nothing;
    when 'status' then update public.r_orders set status=d->>'status' where id=(d->>'id')::bigint;
    when 'paid' then update public.r_orders set paid=true where table_no=(d->>'table')::int and not paid and status<>'cancelled';
    when 'password' then
      if length(d->>'pass')<6 then raise exception 'short_password'; end if;
      update public.r_shop set pass_hash=extensions.crypt(d->>'pass',extensions.gen_salt('bf')) where id=1;
      delete from public.r_sessions where token<>p_token;
    else null;
  end case;
  return (select jsonb_build_object('name',name,'banner',banner,'pay_qr',pay_qr,
    'menu',coalesce((select jsonb_agg(to_jsonb(i) order by category,id) from public.r_items i),'[]'),
    'tables',coalesce((select jsonb_agg(to_jsonb(t) order by no) from public.r_tables t),'[]'),
    'orders',coalesce((select jsonb_agg(to_jsonb(o) order by id) from public.r_orders o where not paid and status<>'cancelled'),'[]')) from public.r_shop where id=1);
end $$;
grant execute on function public.r_login(text,text), public.r_table(uuid,jsonb,boolean), public.r_admin(uuid,text,jsonb) to anon, authenticated;
