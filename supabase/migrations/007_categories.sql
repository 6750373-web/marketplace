alter table public.r_shop add column if not exists categories text[] not null default array['ของกิน','ของทานเล่น','ของหวาน','เครื่องดื่ม'];
create or replace function public.r_categories(p_token uuid, p_add text default null, p_remove text default null) returns text[]
language plpgsql security definer set search_path='' as $$
begin
  if not exists(select 1 from public.r_sessions where token=p_token and expires>now()) then raise exception 'login_required'; end if;
  if btrim(p_add)<>'' then update public.r_shop set categories=array_append(categories,btrim(p_add)) where id=1 and not btrim(p_add)=any(categories); end if;
  if p_remove is not null then
    if exists(select 1 from public.r_items where category=p_remove) then raise exception 'category_in_use'; end if;
    update public.r_shop set categories=array_remove(categories,p_remove) where id=1;
  end if;
  return (select categories from public.r_shop where id=1);
end $$;
grant execute on function public.r_categories(uuid,text,text) to anon, authenticated;
