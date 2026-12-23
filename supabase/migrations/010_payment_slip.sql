begin;
create table public.r_slips(id bigint generated always as identity primary key, visit_id uuid not null references public.r_visits,
  image text not null, amount numeric not null, created timestamptz not null default now());
alter table public.r_slips enable row level security;
-- "told" (customer says they transferred) requires a slip for the current total
create function public.r_need_slip() returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.pay_request='told' and old.pay_request is distinct from 'told' and not exists(select 1 from public.r_slips where visit_id=new.id
      and amount=(select coalesce(sum(total),0) from public.r_orders where visit_id=new.id and status<>'cancelled'))
    then raise exception 'slip_required'; end if;
  return new;
end $$;
create trigger r_need_slip before update on public.r_visits for each row execute function public.r_need_slip();

create function public.r_slip(p_table uuid, p_visit uuid, p_image text) returns void language plpgsql security definer set search_path='' as $$
declare s numeric;
begin
  perform 1 from public.r_visits v join public.r_tables t on t.no=v.table_no where t.token=p_table and v.id=p_visit and v.closed is null for update of v;
  if not found then raise exception 'session_closed'; end if;
  if p_image is null or p_image not like 'data:image/jpeg;base64,%' or length(p_image)>2000000 then raise exception 'bad_image'; end if;
  if (select count(*) from public.r_slips where visit_id=p_visit)>=10 then raise exception 'too_many'; end if;
  select coalesce(sum(total),0) into s from public.r_orders where visit_id=p_visit and status<>'cancelled';
  if s<=0 then raise exception 'nothing_due'; end if;
  insert into public.r_slips(visit_id,image,amount) values(p_visit,p_image,s);
  update public.r_visits set pay_request='told' where id=p_visit;
end $$;

create function public.r_slip_list(p_token uuid, p_visit uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
  if not exists(select 1 from public.r_sessions where token=p_token and expires>now()) then raise exception 'login_required'; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by id) from public.r_slips x where visit_id=p_visit),'[]');
end $$;
grant execute on function public.r_slip(uuid,uuid,text), public.r_slip_list(uuid,uuid) to anon, authenticated;
commit;
