-- ============================================================================
-- Phase 4b: private storage bucket for mandatory measurement photos
-- ============================================================================
-- Object path convention: {society_id}/{tree_id}/{timestamp}.{ext}
-- The bucket is private; the app stores a long-lived signed URL after upload.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'tree-photos',
  'tree-photos',
  false,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do nothing;

drop policy if exists "tree_photos_insert" on storage.objects;
create policy "tree_photos_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'tree-photos'
    and public.current_user_is_active()
    and array_length(storage.foldername(name), 1) >= 2
  );

drop policy if exists "tree_photos_select" on storage.objects;
create policy "tree_photos_select" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'tree-photos'
    and (
      public.current_user_role() = 'super_admin'
      or exists (
        select 1
        from public.trees t
        left join public.houses h on h.id = t.house_id
        where t.id::text = (storage.foldername(name))[2]
          and (
            (t.house_id is not null and public.is_house_member(t.house_id))
            or (
              coalesce(t.society_id, h.society_id) = public.current_user_society_id()
              and public.current_user_role() in ('society_admin', 'environmental_officer')
            )
          )
      )
      or exists (
        select 1 from public.tree_adoptions ta
        where ta.tree_id::text = (storage.foldername(name))[2]
          and ta.user_id = auth.uid()
          and ta.status = 'approved'
      )
    )
  );
