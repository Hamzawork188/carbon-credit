-- Request photos are stored under "<society_id>/requests/<file>".
-- The original tree_photos_select policy only matched "<society>/<tree_id>/<file>"
-- paths, so createSignedUrl() failed for request photos and uploads silently
-- fell back to a local path that other devices/officers could never load.
create policy "tree_photos_requests_select" on storage.objects
for select to authenticated
using (
  bucket_id = 'tree-photos'
  and (storage.foldername(name))[2] = 'requests'
  and (
    ((storage.foldername(name))[1])::uuid = public.current_user_society_id()
    or public.current_user_role() = 'super_admin'
  )
  and public.current_user_is_active()
);
