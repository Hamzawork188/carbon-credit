-- ============================================================================
-- Task 6: Private Photo Storage Limits & Audit Logging Triggers
-- ============================================================================

begin;

-- 1. Ensure tree-photos bucket is private with 5 MB limit and image MIME types only
update storage.buckets
set
  public = false,
  file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
where id = 'tree-photos';

-- 2. Allow reading house verification photos under <society_id>/houses/<file>
drop policy if exists "tree_photos_houses_select" on storage.objects;
create policy "tree_photos_houses_select" on storage.objects
for select to authenticated
using (
  bucket_id = 'tree-photos'
  and (storage.foldername(name))[2] = 'houses'
  and (
    ((storage.foldername(name))[1])::uuid = public.current_user_society_id()
    or public.current_user_role() = 'super_admin'
  )
  and public.current_user_is_active()
);

-- 3. Server-side audit log triggers for approvals, rejections, payments & deletions
create or replace function public.audit_workflow_changes()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_action text;
  v_details jsonb := '{}'::jsonb;
begin
  if tg_table_name = 'houses' then
    if new.verification_status is distinct from old.verification_status then
      v_action := 'house_' || new.verification_status;
      v_details := jsonb_build_object('house_no', new.house_no, 'reason', new.rejection_reason);
    elsif new.deleted_at is not null and old.deleted_at is null then
      v_action := 'delete_house';
      v_details := jsonb_build_object('house_no', new.house_no);
    end if;
  elsif tg_table_name = 'tree_requests' then
    if new.status is distinct from old.status then
      v_action := 'tree_request_' || new.status;
      v_details := jsonb_build_object('label', new.label, 'notes', new.officer_notes);
    end if;
  elsif tg_table_name = 'purchases' then
    if new.status is distinct from old.status then
      v_action := 'purchase_' || new.status;
      v_details := jsonb_build_object('invoice', new.invoice_number, 'quantity', new.quantity);
    end if;
  elsif tg_table_name = 'trees' then
    if new.deleted_at is not null and old.deleted_at is null then
      v_action := 'delete_tree';
      v_details := jsonb_build_object('label', new.label);
    end if;
  end if;

  if v_action is not null then
    insert into public.audit_logs (user_id, action, entity, entity_id, details)
    values (v_uid, v_action, tg_table_name, new.id::text, v_details);
  end if;

  return new;
end;
$$;

drop trigger if exists trg_audit_houses on public.houses;
create trigger trg_audit_houses
  after update on public.houses
  for each row
  execute function public.audit_workflow_changes();

drop trigger if exists trg_audit_tree_requests on public.tree_requests;
create trigger trg_audit_tree_requests
  after update on public.tree_requests
  for each row
  execute function public.audit_workflow_changes();

drop trigger if exists trg_audit_purchases on public.purchases;
create trigger trg_audit_purchases
  after update on public.purchases
  for each row
  execute function public.audit_workflow_changes();

drop trigger if exists trg_audit_trees on public.trees;
create trigger trg_audit_trees
  after update on public.trees
  for each row
  execute function public.audit_workflow_changes();

commit;
