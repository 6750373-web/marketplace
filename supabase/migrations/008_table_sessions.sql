begin;
create table public.r_visits(id uuid primary key default gen_random_uuid(), table_no int not null, opened timestamptz not null default now(),
  closed timestamptz, pay_request text check(pay_request in ('online','told','cash')),
  result text check(result in ('paid','unpaid_approved')), amount numeric, method text, reason text);
create unique index r_one_open on public.r_visits(table_no) where closed is null;
alter table public.r_visits enable row level security;
alter table public.r_orders add column visit_id uuid references public.r_visits;
-- unpaid orders that already exist become each table's current round; nothing is deleted
insert into public.r_visits(table_no) select distinct table_no from public.r_orders where not paid and status<>'cancelled';
update public.r_orders o set visit_id=v.id from public.r_visits v where v.table_no=o.table_no and not o.paid and o.status<>'cancelled';

-- "paid" can only be set by r_bill (staff confirmation)
create function public.r_guard_paid() returns trigger language plpgsql set search_path='' as $$
begin
  if new.paid and not old.paid and current_setting('app.bill', true) is distinct from '1' then raise exception 'use_billing'; end if;
  return new;
end $$;
create trigger r_guard_paid before update on public.r_orders for each row execute function public.r_guard_paid();
create function public.r_guard_table() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.r_orders o join public.r_visits v on v.id=o.visit_id where v.table_no=old.no and v.closed is null and o.status<>'cancelled')
    then raise exception 'table_has_unpaid'; end if;
  return old;
end $$;
create trigger r_guard_table before delete on public.r_tables for each row execute function public.r_guard_table();

drop function public.r_table(uuid,jsonb,boolean);
create function public.r_visit(p_table uuid, p_visit uuid default null, p_items jsonb default null, p_pay text default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare n int; v public.r_visits; l jsonb; s numeric;
begin
  select no into n from public.r_tables where token=p_table for update;
  if n is null then raise exception 'bad_table'; end if;
  if p_visit is null then
    select * into v from public.r_visits where table_no=n and closed is null;
    if not found then insert into public.r_visits(table_no) values(n) returning * into v; end if;
  else
    select * into v from public.r_visits where id=p_visit and table_no=n;
    if not found or v.closed is not null then return jsonb_build_object('ended',true,'table',n); end if;
  end if;
  if p_items is not null then
    if exists(select 1 from jsonb_to_recordset(p_items) x(id bigint, qty int)
        left join public.r_items i on i.id=x.id and i.active where i.id is null or x.qty is null or x.qty<1 or x.qty>50)
      then raise exception 'item_unavailable'; end if;
    select jsonb_agg(jsonb_build_object('name',i.name,'qty',x.qty,'price',i.price)), sum(i.price*x.qty) into l,s
      from jsonb_to_recordset(p_items) x(id bigint, qty int) join public.r_items i on i.id=x.id;
    if l is null then raise exception 'empty_order'; end if;
    insert into public.r_orders(table_no,items,total,visit_id) values(n,l,s,v.id);
    update public.r_visits set pay_request=null where id=v.id returning * into v;
  end if;
  if p_pay in ('online','told','cash') then update public.r_visits set pay_request=p_pay where id=v.id returning * into v; end if;
  return (select jsonb_build_object('visit',v.id,'table',n,'request',v.pay_request,'name',name,'banner',banner,'pay_qr',pay_qr,
    'menu',coalesce((select jsonb_agg(to_jsonb(i) order by category,id) from public.r_items i where active),'[]'),
    'orders',coalesce((select jsonb_agg(to_jsonb(o) order by id) from public.r_orders o where visit_id=v.id and status<>'cancelled'),'[]'))
    from public.r_shop where id=1);
end $$;

create function public.r_bill(p_token uuid, p_action text default 'state', p_visit uuid default null, p_amount numeric default null,
  p_reason text default null, p_pass text default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare v public.r_visits; s numeric;
begin
  if not exists(select 1 from public.r_sessions where token=p_token and expires>now()) then raise exception 'login_required'; end if;
  if p_action in ('paid','force') then
    perform 1 from public.r_tables where no=(select table_no from public.r_visits where id=p_visit) for update;
    select * into v from public.r_visits where id=p_visit and closed is null for update;
    if not found then raise exception 'already_closed'; end if;
    select coalesce(sum(total),0) into s from public.r_orders where visit_id=v.id and status<>'cancelled';
    if p_amount is distinct from s then raise exception 'amount_changed'; end if;
    if p_action='paid' then
      perform set_config('app.bill','1',true);
      update public.r_orders set paid=true where visit_id=v.id and status<>'cancelled';
      update public.r_visits set closed=now(), result='paid', amount=s, method=case when v.pay_request='cash' then 'cash' when v.pay_request is null then 'counter' else 'online' end where id=v.id;
    else
      if coalesce(btrim(p_reason),'')='' then raise exception 'reason_required'; end if;
      if not exists(select 1 from public.r_shop where extensions.crypt(coalesce(p_pass,''),pass_hash)=pass_hash) then raise exception 'wrong_password'; end if;
      update public.r_visits set closed=now(), result='unpaid_approved', amount=s, reason=btrim(p_reason) where id=v.id;
    end if;
  end if;
  return jsonb_build_object(
    'open',coalesce((select jsonb_agg(x order by x.table_no) from (select r.id, r.table_no, r.pay_request, coalesce(sum(o.total),0) as due, count(o.id) as orders,
        coalesce(bool_and(o.status='served'),false) as all_served from public.r_visits r left join public.r_orders o on o.visit_id=r.id and o.status<>'cancelled'
        where r.closed is null group by r.id) x),'[]'),
    'history',coalesce((select jsonb_agg(h) from (select r.*, (select jsonb_agg(to_jsonb(o) order by o.id) from public.r_orders o where o.visit_id=r.id) as orders
        from public.r_visits r where r.closed is not null and r.amount>0 order by r.closed desc limit 30) h),'[]'));
end $$;
grant execute on function public.r_visit(uuid,uuid,jsonb,text), public.r_bill(uuid,text,uuid,numeric,text,text) to anon, authenticated;
commit;
