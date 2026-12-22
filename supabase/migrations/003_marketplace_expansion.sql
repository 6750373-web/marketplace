-- Marketplace expansion. Additive migration: preserves existing orders, stores, products and pickup data.
create extension if not exists pgcrypto with schema extensions;

alter table public.stores add column if not exists description text not null default '';
alter table public.stores add column if not exists category text not null default 'ทั่วไป';
alter table public.stores add column if not exists image_url text;
alter table public.stores add column if not exists opening_time time not null default '08:00';
alter table public.stores add column if not exists closing_time time not null default '18:00';
alter table public.stores add column if not exists closed_weekdays int[] not null default '{}';
alter table public.products add column if not exists description text not null default '';
alter table public.products add column if not exists image_url text;
alter table public.products add column if not exists category text not null default 'ทั่วไป';
alter table public.products add column if not exists view_count bigint not null default 0;
alter table public.orders add column if not exists updated_at timestamptz not null default now();

create table if not exists public.favorite_stores (
 user_id uuid not null references public.profiles(id) on delete cascade,
 store_id uuid not null references public.stores(id) on delete cascade,
 created_at timestamptz not null default now(), primary key(user_id,store_id));
create table if not exists public.favorite_products (
 user_id uuid not null references public.profiles(id) on delete cascade,
 product_id uuid not null references public.products(id) on delete cascade,
 created_at timestamptz not null default now(), primary key(user_id,product_id));
create table if not exists public.recommendation_events (
 id bigint generated always as identity primary key, user_id uuid references public.profiles(id) on delete cascade,
 store_id uuid references public.stores(id) on delete cascade, product_id uuid references public.products(id) on delete cascade,
 event_type text not null check(event_type in ('view','click','favorite','order')), created_at timestamptz not null default now(),
 check(store_id is not null or product_id is not null));
create table if not exists public.user_interests (
 user_id uuid not null references public.profiles(id) on delete cascade, category text not null,
 score numeric not null default 1, updated_at timestamptz not null default now(), primary key(user_id,category));

create table if not exists public.conversations (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.stores(id) on delete cascade,
 buyer_id uuid not null references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(store_id,buyer_id));
create table if not exists public.messages (
 id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.conversations(id) on delete cascade,
 sender_id uuid not null references public.profiles(id) on delete cascade, body text not null default '',
 image_url text, read_at timestamptz, created_at timestamptz not null default now(),
 check(length(body) <= 4000), check(body <> '' or image_url is not null));
create index if not exists messages_conversation_created on public.messages(conversation_id,created_at);

create table if not exists public.store_reviews (
 id uuid primary key default gen_random_uuid(), order_id uuid not null unique references public.orders(id) on delete cascade,
 store_id uuid not null references public.stores(id) on delete cascade, buyer_id uuid not null references public.profiles(id) on delete cascade,
 rating int not null check(rating between 1 and 5), quality_rating int check(quality_rating between 1 and 5),
 service_rating int check(service_rating between 1 and 5), speed_rating int check(speed_rating between 1 and 5),
 body text not null default '', image_urls text[] not null default '{}', seller_reply text,
 seller_replied_at timestamptz, is_hidden boolean not null default false, created_at timestamptz not null default now());
create index if not exists store_reviews_store on public.store_reviews(store_id,created_at desc);
create table if not exists public.review_reports (
 id uuid primary key default gen_random_uuid(), review_id uuid not null references public.store_reviews(id) on delete cascade,
 reporter_id uuid not null references public.profiles(id) on delete cascade, reason text not null,
 created_at timestamptz not null default now(), unique(review_id,reporter_id));

create table if not exists public.notifications (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 kind text not null, title text not null, body text not null default '', link text,
 read_at timestamptz, created_at timestamptz not null default now());
create index if not exists notifications_user_unread on public.notifications(user_id,created_at desc) where read_at is null;
create table if not exists public.notification_preferences (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 chat_enabled boolean not null default true, order_enabled boolean not null default true,
 favorite_store_enabled boolean not null default true, favorite_product_enabled boolean not null default true);

create table if not exists public.pickup_slot_blackouts (
 id uuid primary key default gen_random_uuid(), store_id uuid not null references public.stores(id) on delete cascade,
 starts_at timestamptz not null, ends_at timestamptz not null, reason text not null default '',
 check(ends_at>starts_at));

-- RLS on all new user-facing tables.
DO $$ DECLARE t text; BEGIN
 foreach t in array array['favorite_stores','favorite_products','recommendation_events','user_interests','conversations','messages','store_reviews','review_reports','notifications','notification_preferences','pickup_slot_blackouts'] LOOP
  EXECUTE format('alter table public.%I enable row level security',t);
 END LOOP;
END $$;

DO $$ BEGIN
 create policy favorites_stores_self on public.favorite_stores for all using(user_id=auth.uid()) with check(user_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy favorites_products_self on public.favorite_products for all using(user_id=auth.uid()) with check(user_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy recommendation_events_self on public.recommendation_events for all using(user_id=auth.uid()) with check(user_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy interests_self on public.user_interests for all using(user_id=auth.uid()) with check(user_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy conversations_participants on public.conversations for select using(buyer_id=auth.uid() or public.owns_store(store_id));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy conversations_buyer_insert on public.conversations for insert with check(buyer_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy messages_participant_read on public.messages for select using(exists(select 1 from public.conversations c where c.id=conversation_id and (c.buyer_id=auth.uid() or public.owns_store(c.store_id))));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy messages_participant_insert on public.messages for insert with check(sender_id=auth.uid() and exists(select 1 from public.conversations c where c.id=conversation_id and (c.buyer_id=auth.uid() or public.owns_store(c.store_id))));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy messages_sender_update on public.messages for update using(sender_id=auth.uid() or exists(select 1 from public.conversations c where c.id=conversation_id and (c.buyer_id=auth.uid() or public.owns_store(c.store_id)))) with check(exists(select 1 from public.conversations c where c.id=conversation_id and (c.buyer_id=auth.uid() or public.owns_store(c.store_id))));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy reviews_read on public.store_reviews for select using(not is_hidden or buyer_id=auth.uid() or public.owns_store(store_id));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy reviews_buyer_insert on public.store_reviews for insert with check(buyer_id=auth.uid() and exists(select 1 from public.orders o where o.id=order_id and o.buyer_id=auth.uid() and o.store_id=store_reviews.store_id and o.status='completed'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy reviews_buyer_update on public.store_reviews for update using(buyer_id=auth.uid()) with check(buyer_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy review_reports_self on public.review_reports for insert with check(reporter_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy review_reports_owner_read on public.review_reports for select using(exists(select 1 from public.store_reviews r where r.id=review_id and public.owns_store(r.store_id)));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy notifications_self on public.notifications for all using(user_id=auth.uid()) with check(user_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy notification_preferences_self on public.notification_preferences for all using(user_id=auth.uid()) with check(user_id=auth.uid());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy blackout_owner on public.pickup_slot_blackouts for all using(public.owns_store(store_id)) with check(public.owns_store(store_id));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Review creation is tied to a completed order and order ownership; the unique order_id prevents duplicates.
create or replace function public.submit_store_review(p_order uuid,p_rating int,p_quality int,p_service int,p_speed int,p_body text,p_images text[] default '{}') returns uuid
language plpgsql security definer set search_path='' as $$
declare o public.orders; v_id uuid;
begin
 select * into o from public.orders where id=p_order and buyer_id=auth.uid() and status='completed';
 if not found then raise exception 'review_requires_completed_order'; end if;
 insert into public.store_reviews(order_id,store_id,buyer_id,rating,quality_rating,service_rating,speed_rating,body,image_urls)
 values(o.id,o.store_id,auth.uid(),p_rating,p_quality,p_service,p_speed,coalesce(p_body,''),coalesce(p_images,'{}')) returning id into v_id;
 insert into public.notifications(user_id,kind,title,body,link)
 select owner_id,'review','มีรีวิวใหม่', 'ลูกค้าให้คะแนนร้านของคุณ', '/seller?tab=reviews' from public.stores where id=o.store_id;
 return v_id;
end $$;

create or replace function public.reply_store_review(p_review uuid,p_reply text) returns void
language plpgsql security definer set search_path='' as $$
begin
 update public.store_reviews r set seller_reply=left(p_reply,2000),seller_replied_at=now()
 where r.id=p_review and public.owns_store(r.store_id) and length(trim(p_reply))>0;
 if not found then raise exception 'review_not_found'; end if;
 insert into public.notifications(user_id,kind,title,body,link)
 select buyer_id,'review_reply','ร้านค้าตอบกลับรีวิว',left(p_reply,180),'/orders' from public.store_reviews where id=p_review;
end $$;

create or replace function public.open_store_chat(p_store uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare v uuid;
begin
 if auth.uid() is null or not exists(select 1 from public.stores where id=p_store and is_open) then raise exception 'store_unavailable'; end if;
 insert into public.conversations(store_id,buyer_id) values(p_store,auth.uid()) on conflict(store_id,buyer_id) do update set updated_at=now() returning id into v;
 return v;
end $$;

create or replace function public.send_chat_message(p_conversation uuid,p_body text,p_image text default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare c public.conversations; v uuid; recipient uuid;
begin
 select * into c from public.conversations where id=p_conversation and (buyer_id=auth.uid() or public.owns_store(store_id));
 if not found then raise exception 'conversation_not_found'; end if;
 if length(trim(coalesce(p_body,'')))=0 and p_image is null then raise exception 'empty_message'; end if;
 insert into public.messages(conversation_id,sender_id,body,image_url) values(p_conversation,auth.uid(),left(coalesce(p_body,''),4000),p_image) returning id into v;
 update public.conversations set updated_at=now() where id=p_conversation;
 recipient := case when auth.uid()=c.buyer_id then (select owner_id from public.stores where id=c.store_id) else c.buyer_id end;
 insert into public.notifications(user_id,kind,title,body,link)
 select recipient,'chat','ข้อความใหม่',left(coalesce(p_body,'ส่งรูปภาพ'),180),'/chat'
 where exists(select 1 from public.notification_preferences n where n.user_id=recipient and n.chat_enabled);
 return v;
end $$;

create or replace function public.mark_conversation_read(p_conversation uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 update public.messages set read_at=now() where conversation_id=p_conversation and sender_id<>auth.uid() and read_at is null
 and exists(select 1 from public.conversations c where c.id=p_conversation and (c.buyer_id=auth.uid() or public.owns_store(c.store_id)));
end $$;

create or replace function public.track_market_event(p_store uuid,p_product uuid,p_event text) returns void
language plpgsql security definer set search_path='' as $$
declare cat text;
begin
 if auth.uid() is null or p_event not in ('view','click','favorite','order') then return; end if;
 insert into public.recommendation_events(user_id,store_id,product_id,event_type) values(auth.uid(),p_store,p_product,p_event);
 if p_product is not null then select category into cat from public.products where id=p_product;
 elsif p_store is not null then select category into cat from public.stores where id=p_store; end if;
 if cat is not null then insert into public.user_interests(user_id,category,score) values(auth.uid(),cat,case p_event when 'order' then 5 when 'favorite' then 3 else 1 end)
 on conflict(user_id,category) do update set score=public.user_interests.score+excluded.score,updated_at=now(); end if;
end $$;

create or replace function public.marketplace_recommendations() returns table(kind text,entity_id uuid,store_id uuid,name text,description text,price numeric,stock int,image_url text,store_name text,rating numeric,sales_count bigint,score numeric)
language sql stable security definer set search_path='' as $$
 with sr as(select store_id,avg(rating)::numeric(3,2) rating,count(*) n from public.store_reviews where not is_hidden group by store_id),
 os as(select oi.product_id,sum(oi.quantity)::bigint sales_count from public.order_items oi join public.orders o on o.id=oi.order_id where o.status<>'cancelled' group by oi.product_id),
 pr as(select p.id,p.store_id,p.name,p.description,p.price,p.stock,p.image_url,p.category,p.view_count,
  coalesce(sum(case when e.event_type='order' then 8 when e.event_type='favorite' then 4 when e.event_type='click' then 2 else 1 end),0) engagement,coalesce(max(os.sales_count),0) sales_count
  from public.products p left join public.recommendation_events e on e.product_id=p.id and e.user_id=auth.uid() left join os on os.product_id=p.id
  where p.is_active and p.stock>0 group by p.id),
 scored as(select p.*,s.name store_name,coalesce(sr.rating,0) rating,
  (p.engagement + p.view_count*0.03 + p.sales_count*3 + coalesce(ui.score,0)*2) score
  from pr p join public.stores s on s.id=p.store_id and s.is_open left join sr on sr.store_id=s.id
  left join public.user_interests ui on ui.user_id=auth.uid() and ui.category=p.category)
 select 'product',id,store_id,name,description,price,stock,image_url,store_name,rating,sales_count,score from scored order by score desc,rating desc limit 30
$$;

-- Seller notification for favorite-store product additions (trigger only emits a notification; no customer data exposure).
create or replace function public.notify_favorite_store_product() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.notifications(user_id,kind,title,body,link)
 select f.user_id,'favorite_product','ร้านโปรดเพิ่มสินค้าใหม่',new.name,'/shop?store='||new.store_id
 from public.favorite_stores f join public.notification_preferences n on n.user_id=f.user_id and n.favorite_store_enabled
 where f.store_id=new.store_id and new.is_active;
 return new;
end $$;
DROP TRIGGER IF EXISTS favorite_store_new_product ON public.products;
create trigger favorite_store_new_product after insert on public.products for each row execute function public.notify_favorite_store_product();

-- Storage bucket for public product/store/review/chat image assets. Private authorization for chat is enforced by object path policies.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('marketplace-media','marketplace-media',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
DO $$ BEGIN
 create policy marketplace_media_public_read on storage.objects for select using(bucket_id='marketplace-media');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy marketplace_media_authenticated_upload on storage.objects for insert to authenticated with check(bucket_id='marketplace-media' and (storage.foldername(name))[1]=auth.uid()::text);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy marketplace_media_owner_update on storage.objects for update to authenticated using(bucket_id='marketplace-media' and owner_id=auth.uid()::text) with check(bucket_id='marketplace-media' and owner_id=auth.uid()::text);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Grants complement RLS; RLS remains the actual row-level security boundary.
grant select,insert,update,delete on public.favorite_stores,public.favorite_products,public.recommendation_events,public.user_interests,public.conversations,public.messages,public.store_reviews,public.review_reports,public.notifications,public.notification_preferences,public.pickup_slot_blackouts to authenticated;
grant select on public.store_reviews,public.stores,public.products,public.pickup_slots,public.orders,public.order_items,public.pickup_reservations,public.profiles to anon,authenticated;
grant usage,select on all sequences in schema public to authenticated;
grant execute on function public.submit_store_review(uuid,int,int,int,int,text,text[]),public.reply_store_review(uuid,text),public.open_store_chat(uuid),public.send_chat_message(uuid,text,text),public.mark_conversation_read(uuid),public.track_market_event(uuid,uuid,text),public.marketplace_recommendations() to authenticated;
revoke execute on function public.submit_store_review(uuid,int,int,int,int,text,text[]),public.reply_store_review(uuid,text),public.open_store_chat(uuid),public.send_chat_message(uuid,text,text),public.mark_conversation_read(uuid),public.track_market_event(uuid,uuid,text),public.marketplace_recommendations() from anon,public;

alter table public.stores add column if not exists created_at timestamptz not null default now();
alter table public.products add column if not exists created_at timestamptz not null default now();
-- Private chat attachments: the object path begins with the conversation UUID.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('marketplace-chat-media','marketplace-chat-media',false,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
DO $$ BEGIN
 create policy chat_media_upload on storage.objects for insert to authenticated with check(
  bucket_id='marketplace-chat-media' and (storage.foldername(name))[1] is not null and
  exists(select 1 from public.conversations c where c.id=(storage.foldername(name))[1]::uuid and
   (c.buyer_id=auth.uid() or public.owns_store(c.store_id))));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy chat_media_read on storage.objects for select to authenticated using(
  bucket_id='marketplace-chat-media' and exists(select 1 from public.conversations c where c.id=(storage.foldername(name))[1]::uuid and
   (c.buyer_id=auth.uid() or public.owns_store(c.store_id))));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
-- Default notification preferences are created for every new account.
create or replace function public.init_marketplace_preferences() returns trigger language plpgsql security definer set search_path='' as $$
begin insert into public.notification_preferences(user_id) values(new.id) on conflict(user_id) do nothing; return new; end $$;
DROP TRIGGER IF EXISTS init_marketplace_preferences_after_profile ON public.profiles;
create trigger init_marketplace_preferences_after_profile after insert on public.profiles for each row execute function public.init_marketplace_preferences();
insert into public.notification_preferences(user_id) select id from public.profiles on conflict(user_id) do nothing;
-- Read markers are written only through mark_conversation_read; prevent direct message edits.
DROP POLICY IF EXISTS messages_sender_update ON public.messages;

create or replace function public.get_slots(p_store uuid,p_date date)
returns table(slot_id uuid,starts_at timestamptz,ends_at timestamptz,booked int,capacity int,state text)
language sql stable security definer set search_path='' as $$
 select s.id,s.starts_at,s.ends_at,count(r.id)::int,s.capacity,
 case when s.is_closed or s.starts_at<now()+(select make_interval(mins=>prep_minutes) from public.stores where id=s.store_id)
  or exists(select 1 from public.pickup_slot_blackouts b where b.store_id=s.store_id and b.starts_at<s.ends_at and b.ends_at>s.starts_at)
 then 'closed' when count(r.id)>=s.capacity then 'full' else 'available' end
 from public.pickup_slots s left join public.pickup_reservations r on r.slot_id=s.id and r.status<>'cancelled'
 where s.store_id=p_store and (s.starts_at at time zone 'Asia/Bangkok')::date=p_date
 group by s.id order by s.starts_at
$$;

create or replace function public.reschedule_order(p_order uuid,p_slot uuid) returns void
language plpgsql security definer set search_path='' as $$
declare old_slot uuid; s public.pickup_slots; v_no int;
begin
 select r.slot_id into old_slot from public.pickup_reservations r join public.orders o on o.id=r.order_id
 where o.id=p_order and o.buyer_id=auth.uid() and o.status='pending' and o.payment_status='unpaid' for update of r;
 if not found then raise exception 'cannot_reschedule'; end if;
 select * into s from public.pickup_slots where id=p_slot for update;
 if not found or s.is_closed or s.starts_at<now()+(select make_interval(mins=>prep_minutes) from public.stores where id=s.store_id)
 or exists(select 1 from public.pickup_slot_blackouts b where b.store_id=s.store_id and b.starts_at<s.ends_at and b.ends_at>s.starts_at)
 then raise exception 'slot_unavailable'; end if;
 if (select store_id from public.orders where id=p_order)<>s.store_id then raise exception 'slot_unavailable'; end if;
 if (select count(*) from public.pickup_reservations where slot_id=p_slot and status<>'cancelled')>=s.capacity then raise exception 'slot_full'; end if;
 select coalesce(max(queue_no),0)+1 into v_no from public.pickup_reservations where slot_id=p_slot;
 update public.pickup_reservations set slot_id=p_slot,queue_no=v_no where order_id=p_order;
end $$;

create or replace function public.notify_order_activity() returns trigger language plpgsql security definer set search_path='' as $$
declare recipient uuid; heading text; detail text;
begin
 if TG_OP='INSERT' then
  select owner_id into recipient from public.stores where id=new.store_id;
  heading:='มีคำสั่งซื้อใหม่'; detail:='มีลูกค้าสั่งซื้อสินค้าในร้านของคุณ';
 elsif new.status is distinct from old.status or new.payment_status is distinct from old.payment_status then
  recipient:=new.buyer_id; heading:='อัปเดตคำสั่งซื้อ'; detail:='สถานะคำสั่งซื้อ: '||new.status||' · '||new.payment_status;
 else return new; end if;
 insert into public.notifications(user_id,kind,title,body,link)
 select recipient,'order',heading,detail,case when TG_OP='INSERT' then '/seller' else '/orders' end
 where recipient is not null and exists(select 1 from public.notification_preferences p where p.user_id=recipient and p.order_enabled);
 return new;
end $$;
DROP TRIGGER IF EXISTS marketplace_order_created ON public.orders;
create trigger marketplace_order_created after insert on public.orders for each row execute function public.notify_order_activity();
DROP TRIGGER IF EXISTS marketplace_order_updated ON public.orders;
create trigger marketplace_order_updated after update of status,payment_status on public.orders for each row execute function public.notify_order_activity();

grant execute on function public.reschedule_order(uuid,uuid) to authenticated;
revoke execute on function public.reschedule_order(uuid,uuid) from anon,public;
-- Enable database change streams for the live chat and notification inbox when the publication exists.
DO $$ BEGIN
 alter publication supabase_realtime add table public.messages;
EXCEPTION WHEN duplicate_object THEN NULL; WHEN undefined_object THEN NULL; END $$;
DO $$ BEGIN
 alter publication supabase_realtime add table public.notifications;
EXCEPTION WHEN duplicate_object THEN NULL; WHEN undefined_object THEN NULL; END $$;
DO $$ BEGIN
 alter publication supabase_realtime add table public.orders;
EXCEPTION WHEN duplicate_object THEN NULL; WHEN undefined_object THEN NULL; END $$;

DO $$ BEGIN
 create policy profiles_shared_context on public.profiles for select using(id=auth.uid() or
  exists(select 1 from public.conversations c where c.buyer_id=profiles.id and public.owns_store(c.store_id)) or
  exists(select 1 from public.orders o where o.buyer_id=profiles.id and public.owns_store(o.store_id)) or
  exists(select 1 from public.store_reviews r where r.buyer_id=profiles.id and public.owns_store(r.store_id)));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

create or replace function public.place_order(p_slot uuid,p_items jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare s public.pickup_slots; v_order uuid; v_price numeric; v_total numeric:=0; i record;
begin
 if auth.uid() is null then raise exception 'not_authenticated'; end if;
 select * into s from public.pickup_slots where id=p_slot for update;
 if not found or s.is_closed or s.starts_at<now()+(select make_interval(mins=>prep_minutes) from public.stores where id=s.store_id)
  or exists(select 1 from public.pickup_slot_blackouts b where b.store_id=s.store_id and b.starts_at<s.ends_at and b.ends_at>s.starts_at)
 then raise exception 'slot_unavailable'; end if;
 if (select count(*) from public.pickup_reservations where slot_id=p_slot and status<>'cancelled')>=s.capacity then raise exception 'slot_full'; end if;
 if coalesce(jsonb_array_length(p_items),0)=0 then raise exception 'empty_order'; end if;
 insert into public.orders(store_id,buyer_id) values(s.store_id,auth.uid()) returning id into v_order;
 for i in select product_id,sum(quantity)::int quantity,min(quantity) lowest from jsonb_to_recordset(p_items) as x(product_id uuid,quantity int) group by product_id order by product_id loop
  if i.lowest is null or i.lowest<=0 then raise exception 'invalid_quantity'; end if;
  update public.products set stock=stock-i.quantity where id=i.product_id and store_id=s.store_id and is_active and stock>=i.quantity returning price into v_price;
  if not found then raise exception 'product_unavailable'; end if;
  insert into public.order_items values(v_order,i.product_id,i.quantity,v_price);
  v_total:=v_total+v_price*i.quantity;
 end loop;
 update public.orders set total=v_total where id=v_order;
 insert into public.pickup_reservations(order_id,slot_id,queue_no) select v_order,p_slot,coalesce(max(queue_no),0)+1 from public.pickup_reservations where slot_id=p_slot;
 insert into public.recommendation_events(user_id,store_id,event_type) values(auth.uid(),s.store_id,'order');
 return v_order;
end $$;
grant select,insert,update on public.stores,public.products,public.pickup_slots to authenticated;
grant update on public.profiles to authenticated;
grant select,update on public.notifications,public.notification_preferences to authenticated;
grant select on public.conversations,public.messages,public.store_reviews,public.review_reports,public.favorite_stores,public.favorite_products to authenticated;

create or replace function public.track_market_event(p_store uuid,p_product uuid,p_event text) returns void
language plpgsql security definer set search_path='' as $$
declare cat text;
begin
 if auth.uid() is null or p_event not in ('view','click','favorite','order') then return; end if;
 insert into public.recommendation_events(user_id,store_id,product_id,event_type) values(auth.uid(),p_store,p_product,p_event);
 if p_product is not null then
  select category into cat from public.products where id=p_product;
  if p_event='view' then update public.products set view_count=view_count+1 where id=p_product; end if;
 elsif p_store is not null then select category into cat from public.stores where id=p_store; end if;
 if cat is not null then insert into public.user_interests(user_id,category,score) values(auth.uid(),cat,case p_event when 'order' then 5 when 'favorite' then 3 else 1 end)
 on conflict(user_id,category) do update set score=public.user_interests.score+excluded.score,updated_at=now(); end if;
end $$;

create or replace function public.seller_store_stats(p_store uuid) returns table(favorite_count bigint,product_views bigint,total_orders bigint,total_sales numeric)
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.owns_store(p_store) then raise exception 'not_allowed'; end if;
 return query select (select count(*) from public.favorite_stores f where f.store_id=p_store),
  (select coalesce(sum(p.view_count),0) from public.products p where p.store_id=p_store),
  (select count(*) from public.orders o where o.store_id=p_store and o.status<>'cancelled'),
  (select coalesce(sum(o.total),0) from public.orders o where o.store_id=p_store and o.status='completed');
end $$;
grant execute on function public.seller_store_stats(uuid) to authenticated;
revoke execute on function public.seller_store_stats(uuid) from anon,public;

create or replace function public.notify_favorite_product_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.price is distinct from old.price then
  insert into public.notifications(user_id,kind,title,body,link)
  select f.user_id,'favorite_price','สินค้าที่คุณบันทึกไว้เปลี่ยนราคา',new.name||' · ราคาใหม่ '||new.price||' บาท','/favorites'
  from public.favorite_products f join public.notification_preferences n on n.user_id=f.user_id and n.favorite_product_enabled
  where f.product_id=new.id;
 end if;
 return new;
end $$;
DROP TRIGGER IF EXISTS favorite_product_price_change ON public.products;
create trigger favorite_product_price_change after update of price on public.products for each row execute function public.notify_favorite_product_change();

create or replace function public.get_slots(p_store uuid,p_date date)
returns table(slot_id uuid,starts_at timestamptz,ends_at timestamptz,booked int,capacity int,state text)
language sql stable security definer set search_path='' as $$
 select s.id,s.starts_at,s.ends_at,count(r.id)::int,s.capacity,
 case when not st.is_open or s.is_closed or s.starts_at<now()+make_interval(mins=>st.prep_minutes)
  or (s.starts_at at time zone 'Asia/Bangkok')::time<st.opening_time
  or (s.ends_at at time zone 'Asia/Bangkok')::time>st.closing_time
  or extract(dow from s.starts_at at time zone 'Asia/Bangkok')::int=any(st.closed_weekdays)
  or exists(select 1 from public.pickup_slot_blackouts b where b.store_id=s.store_id and b.starts_at<s.ends_at and b.ends_at>s.starts_at)
 then 'closed' when count(r.id)>=s.capacity then 'full' else 'available' end
 from public.pickup_slots s join public.stores st on st.id=s.store_id
 left join public.pickup_reservations r on r.slot_id=s.id and r.status<>'cancelled'
 where s.store_id=p_store and (s.starts_at at time zone 'Asia/Bangkok')::date=p_date
 group by s.id,st.prep_minutes,st.opening_time,st.closing_time,st.closed_weekdays order by s.starts_at
$$;

create or replace function public.reschedule_order(p_order uuid,p_slot uuid) returns void
language plpgsql security definer set search_path='' as $$
declare old_slot uuid; s public.pickup_slots; st public.stores; v_no int;
begin
 select r.slot_id into old_slot from public.pickup_reservations r join public.orders o on o.id=r.order_id
 where o.id=p_order and (o.buyer_id=auth.uid() or public.owns_store(o.store_id)) and o.status='pending' and o.payment_status='unpaid' for update of r;
 if not found then raise exception 'cannot_reschedule'; end if;
 select * into s from public.pickup_slots where id=p_slot for update;
 select * into st from public.stores where id=s.store_id;
 if not found or not st.is_open or s.is_closed or s.starts_at<now()+make_interval(mins=>st.prep_minutes)
  or (s.starts_at at time zone 'Asia/Bangkok')::time<st.opening_time
  or (s.ends_at at time zone 'Asia/Bangkok')::time>st.closing_time
  or extract(dow from s.starts_at at time zone 'Asia/Bangkok')::int=any(st.closed_weekdays)
  or exists(select 1 from public.pickup_slot_blackouts b where b.store_id=s.store_id and b.starts_at<s.ends_at and b.ends_at>s.starts_at)
 then raise exception 'slot_unavailable'; end if;
 if (select store_id from public.orders where id=p_order)<>s.store_id then raise exception 'slot_unavailable'; end if;
 if (select count(*) from public.pickup_reservations where slot_id=p_slot and status<>'cancelled')>=s.capacity then raise exception 'slot_full'; end if;
 select coalesce(max(queue_no),0)+1 into v_no from public.pickup_reservations where slot_id=p_slot;
 update public.pickup_reservations set slot_id=p_slot,queue_no=v_no where order_id=p_order;
end $$;

create or replace function public.place_order(p_slot uuid,p_items jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare s public.pickup_slots; st public.stores; v_order uuid; v_price numeric; v_total numeric:=0; i record;
begin
 if auth.uid() is null then raise exception 'not_authenticated'; end if;
 select * into s from public.pickup_slots where id=p_slot for update;
 if not found then raise exception 'slot_unavailable'; end if;
 select * into st from public.stores where id=s.store_id;
 if not st.is_open or s.is_closed or s.starts_at<now()+make_interval(mins=>st.prep_minutes)
  or (s.starts_at at time zone 'Asia/Bangkok')::time<st.opening_time
  or (s.ends_at at time zone 'Asia/Bangkok')::time>st.closing_time
  or extract(dow from s.starts_at at time zone 'Asia/Bangkok')::int=any(st.closed_weekdays)
  or exists(select 1 from public.pickup_slot_blackouts b where b.store_id=s.store_id and b.starts_at<s.ends_at and b.ends_at>s.starts_at)
 then raise exception 'slot_unavailable'; end if;
 if (select count(*) from public.pickup_reservations where slot_id=p_slot and status<>'cancelled')>=s.capacity then raise exception 'slot_full'; end if;
 if coalesce(jsonb_array_length(p_items),0)=0 then raise exception 'empty_order'; end if;
 insert into public.orders(store_id,buyer_id) values(s.store_id,auth.uid()) returning id into v_order;
 for i in select product_id,sum(quantity)::int quantity,min(quantity) lowest from jsonb_to_recordset(p_items) as x(product_id uuid,quantity int) group by product_id order by product_id loop
  if i.lowest is null or i.lowest<=0 then raise exception 'invalid_quantity'; end if;
  update public.products set stock=stock-i.quantity where id=i.product_id and store_id=s.store_id and is_active and stock>=i.quantity returning price into v_price;
  if not found then raise exception 'product_unavailable'; end if;
  insert into public.order_items values(v_order,i.product_id,i.quantity,v_price);
  v_total:=v_total+v_price*i.quantity;
 end loop;
 update public.orders set total=v_total where id=v_order;
 insert into public.pickup_reservations(order_id,slot_id,queue_no) select v_order,p_slot,coalesce(max(queue_no),0)+1 from public.pickup_reservations where slot_id=p_slot;
 insert into public.recommendation_events(user_id,store_id,event_type) values(auth.uid(),s.store_id,'order');
 return v_order;
end $$;
-- Reviews are immutable after submission; sellers may only reply through the RPC above.
DROP POLICY IF EXISTS reviews_buyer_update ON public.store_reviews;

-- Optional moderator accounts. Add trusted user UUIDs here from the SQL editor; no client can self-promote.
create table if not exists public.marketplace_admins(
 user_id uuid primary key references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now());
alter table public.marketplace_admins enable row level security;
create or replace function public.is_marketplace_admin() returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.marketplace_admins where user_id=auth.uid())
$$;
create or replace function public.admin_moderate_review(p_review uuid,p_hidden boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.is_marketplace_admin() then raise exception 'not_allowed'; end if;
 update public.store_reviews set is_hidden=p_hidden where id=p_review;
 if not found then raise exception 'review_not_found'; end if;
end $$;
DO $$ BEGIN
 create policy reviews_admin_read on public.store_reviews for select using(public.is_marketplace_admin());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN
 create policy review_reports_admin_read on public.review_reports for select using(public.is_marketplace_admin());
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
grant execute on function public.is_marketplace_admin(),public.admin_moderate_review(uuid,boolean) to authenticated;
revoke execute on function public.admin_moderate_review(uuid,boolean) from anon,public;
revoke execute on function public.is_marketplace_admin() from anon,public;
grant execute on function public.is_marketplace_admin() to anon,authenticated;
