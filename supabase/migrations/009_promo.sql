begin;
alter table public.r_items add column recommended boolean not null default false, add column promo_price numeric check(promo_price>0);
-- p_promo: null = keep, 0 = remove promotion, other = new promotion price (must be below the normal price)
create function public.r_tag(p_token uuid, p_ids bigint[], p_recommended boolean default null, p_promo numeric default null) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not exists(select 1 from public.r_sessions where token=p_token and expires>now()) then raise exception 'login_required'; end if;
  if p_promo>0 and exists(select 1 from public.r_items where id=any(p_ids) and price<=p_promo) then raise exception 'promo_too_high'; end if;
  update public.r_items set recommended=coalesce(p_recommended,recommended),
    promo_price=case when p_promo is null then promo_price else nullif(p_promo,0) end where id=any(p_ids);
end $$;
grant execute on function public.r_tag(uuid,bigint[],boolean,numeric) to anon, authenticated;
-- charge the promotion price when ordering
do $do$
declare src text := pg_get_functiondef('public.r_visit(uuid,uuid,jsonb,text)'::regprocedure);
  a text := $a$'price',i.price)), sum(i.price*x.qty)$a$;
begin
  if position(a in src)=0 then raise exception 'r_visit was changed, promotion not installed'; end if;
  execute replace(src, a, $b$'price',least(i.price,coalesce(i.promo_price,i.price)))), sum(least(i.price,coalesce(i.promo_price,i.price))*x.qty)$b$);
end $do$;
commit;
