create table public.store_reviews (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders,
  store_id uuid not null references public.stores,
  buyer_id uuid not null default auth.uid() references public.profiles,
  rating int not null check (rating between 1 and 5),
  comment text not null default '' check (length(comment) <= 1000),
  created_at timestamptz not null default now()
);
create table public.review_replies (
  review_id uuid primary key references public.store_reviews on delete cascade,
  body text not null check (length(body) between 1 and 1000)
);
create table public.favorite_stores (
  user_id uuid not null default auth.uid() references public.profiles,
  store_id uuid not null references public.stores on delete cascade,
  primary key (user_id, store_id)
);
create table public.favorite_products (
  user_id uuid not null default auth.uid() references public.profiles,
  product_id uuid not null references public.products on delete cascade,
  primary key (user_id, product_id)
);
create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores,
  buyer_id uuid not null default auth.uid() references public.profiles,
  unique (store_id, buyer_id)
);
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations on delete cascade,
  sender_id uuid not null default auth.uid() references public.profiles,
  body text not null check (length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index on public.store_reviews (store_id, created_at desc);
create index on public.messages (conversation_id, created_at);

alter table public.store_reviews enable row level security;
alter table public.review_replies enable row level security;
alter table public.favorite_stores enable row level security;
alter table public.favorite_products enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;

create policy reviews_read on public.store_reviews for select using (true);
-- only the buyer of a completed order, never the store's own owner; no update or delete policy
create policy reviews_add on public.store_reviews for insert with check (
  buyer_id = auth.uid() and not public.owns_store(store_id) and exists (
    select 1 from public.orders o where o.id = order_id and o.buyer_id = auth.uid()
      and o.store_id = store_reviews.store_id and o.status = 'completed'));
create policy replies_read on public.review_replies for select using (true);
create policy replies_add on public.review_replies for insert with check (
  exists (select 1 from public.store_reviews r where r.id = review_id and public.owns_store(r.store_id)));
create policy fav_stores on public.favorite_stores for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy fav_products on public.favorite_products for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy conv_read on public.conversations for select using (buyer_id = auth.uid() or public.owns_store(store_id));
create policy conv_add on public.conversations for insert with check (buyer_id = auth.uid());
-- conversations RLS applies inside these subqueries
create policy msg_read on public.messages for select using (exists (select 1 from public.conversations c where c.id = conversation_id));
create policy msg_add on public.messages for insert with check (
  sender_id = auth.uid() and exists (select 1 from public.conversations c where c.id = conversation_id));

create function public.store_stats() returns table (store_id uuid, sold int, reviews int, average numeric)
language sql stable security definer set search_path = '' as $$
  select s.id,
    (select count(*)::int from public.orders o where o.store_id = s.id and o.status = 'completed'),
    (select count(*)::int from public.store_reviews r where r.store_id = s.id),
    (select round(avg(r.rating), 1) from public.store_reviews r where r.store_id = s.id)
  from public.stores s
$$;

alter publication supabase_realtime add table public.messages;
