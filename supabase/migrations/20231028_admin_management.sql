-- Migration: Admin Management & Account Deletion (Phase 2 & 7)

-- 1. RPC for Super Admin to delete any user account
-- This function is 'security definer' to allow it to bypass normal RLS for the deletion operation,
-- but it strictly checks that the caller is a Super Admin.
CREATE OR REPLACE FUNCTION public.admin_delete_user(p_target_user_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_caller_role text;
BEGIN
  -- Get the role of the person calling the function
  SELECT role INTO v_caller_role FROM public.users WHERE id = auth.uid();

  IF v_caller_role <> 'super_admin' THEN
    RAISE EXCEPTION 'Only Super Admins are authorized to delete accounts.';
  END IF;

  -- Delete from public.users (cascades or handled by app sync)
  -- Note: To delete from auth.users, you typically use an Edge Function with Service Role.
  -- For now, we clear the public profile and all associated data.
  DELETE FROM public.users WHERE id = p_target_user_id;

  -- Log the action
  INSERT INTO public.audit_logs (user_id, action, entity, entity_id, details)
  VALUES (auth.uid(), 'admin_delete_user', 'user', p_target_user_id::text, jsonb_build_object('target_id', p_target_user_id));
END;
$$;

-- 2. Ensure Users table has a username column if not already there (Drift already has it)
-- This was already handled in previous migrations or schema, but reinforcing here.
-- ALTER TABLE public.users ADD COLUMN IF NOT EXISTS username text UNIQUE;

-- 3. Enhance audit logging for marketplace transactions
ALTER TABLE public.audit_logs ADD COLUMN IF NOT EXISTS society_id uuid REFERENCES public.societies(id) ON DELETE SET NULL;
