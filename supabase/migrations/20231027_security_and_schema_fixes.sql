-- Migration: Security Hardening & Schema Fixes (Phase 2 & 3)

-- 1. Fix Tree Schema: Allow public trees (nullable house_id)
ALTER TABLE IF EXISTS public.trees ALTER COLUMN house_id DROP NOT NULL;

-- 2. Harden Tree Verification: Default should be pending
ALTER TABLE IF EXISTS public.trees ALTER COLUMN verification_status SET DEFAULT 'pending_verification';

-- 3. Security Trigger: Prevent Residents from self-approving trees
CREATE OR REPLACE FUNCTION public.handle_tree_verification_security()
RETURNS TRIGGER AS $$
BEGIN
  -- If verification_status is changing or being set to verified
  IF (NEW.verification_status = 'verified' AND (OLD.verification_status IS DISTINCT FROM 'verified' OR OLD IS NULL)) THEN
    IF public.current_user_role() NOT IN ('society_admin', 'environmental_officer', 'super_admin') THEN
      RAISE EXCEPTION 'Only admins or officers can verify trees.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS tr_tree_verification_security ON public.trees;
CREATE TRIGGER tr_tree_verification_security
BEFORE INSERT OR UPDATE ON public.trees
FOR EACH ROW EXECUTE FUNCTION public.handle_tree_verification_security();

-- 4. Security Trigger: Prevent role/society escalation by users
CREATE OR REPLACE FUNCTION public.handle_user_update_security()
RETURNS TRIGGER AS $$
BEGIN
  IF (OLD.role IS DISTINCT FROM NEW.role OR OLD.society_id IS DISTINCT FROM NEW.society_id OR OLD.status IS DISTINCT FROM NEW.status) THEN
    IF public.current_user_role() <> 'super_admin' THEN
       -- Society Admin can manage users in their society, but maybe not change roles of others to super_admin.
       -- For now, restrict role/society changes to Super Admin as per requirements.
       RAISE EXCEPTION 'Unauthorized to change role, society, or status.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS tr_user_update_security ON public.users;
CREATE TRIGGER tr_user_update_security
BEFORE UPDATE ON public.users
FOR EACH ROW EXECUTE FUNCTION public.handle_user_update_security();

-- 5. Fix House Registration: Default to pending
ALTER TABLE IF EXISTS public.houses ALTER COLUMN verification_status SET DEFAULT 'pending_verification';

-- 6. Security Trigger: Prevent self-approval of houses
CREATE OR REPLACE FUNCTION public.handle_house_verification_security()
RETURNS TRIGGER AS $$
BEGIN
  IF (NEW.verification_status = 'approved' AND (OLD.verification_status IS DISTINCT FROM 'approved' OR OLD IS NULL)) THEN
    IF public.current_user_role() NOT IN ('society_admin', 'super_admin') THEN
      RAISE EXCEPTION 'Only Society Admin or Super Admin can approve houses.';
    END IF;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS tr_house_verification_security ON public.houses;
CREATE TRIGGER tr_house_verification_security
BEFORE INSERT OR UPDATE ON public.houses
FOR EACH ROW EXECUTE FUNCTION public.handle_house_verification_security();

-- 7. Secure Staff Provisioning Helper
-- Note: Real auth.users creation requires Edge Function or Service Role.
-- This RPC helps link an existing auth user safely.
CREATE OR REPLACE FUNCTION public.provision_staff_account(
  p_user_id uuid,
  p_name text,
  p_email text,
  p_role text,
  p_society_id uuid
)
RETURNS public.users
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  v_user public.users%rowtype;
BEGIN
  IF public.current_user_role() <> 'super_admin' THEN
    RAISE EXCEPTION 'Only Super Admin can provision staff.';
  END IF;

  IF p_role NOT IN ('society_admin', 'environmental_officer') THEN
    RAISE EXCEPTION 'Invalid staff role.';
  END IF;

  INSERT INTO public.users (id, name, email, role, society_id, status, email_verified)
  VALUES (p_user_id, p_name, p_email, p_role, p_society_id, 'active', true)
  ON CONFLICT (id) DO UPDATE
    SET role = EXCLUDED.role,
        society_id = EXCLUDED.society_id,
        updated_at = now()
  RETURNING * INTO v_user;

  RETURN v_user;
END;
$$;
