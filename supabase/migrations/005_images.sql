alter table public.stores add column if not exists banner_url text, add column if not exists pay_qr_url text;
alter table public.products add column if not exists image_url text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('images', 'images', true, 2097152, array['image/jpeg','image/png','image/webp']) on conflict (id) do nothing;
-- each user may upload only into a folder named after their own id
create policy images_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'images' and (storage.foldername(name))[1] = auth.uid()::text);
