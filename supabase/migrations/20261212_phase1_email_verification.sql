-- ============================================================================
-- Phase 1: email verification hardening (PROPOSAL - not applied yet)
--
-- Purpose
--   Older accounts were created while "Confirm email" was OFF, so Supabase
--   auto-confirmed them and `email_confirmed_at` is not proof that the owner
--   ever received a code. This migration flags those legacy accounts for a
--   one-time email OTP step-up, while exempting Super Admin and demo accounts
--   so nobody is locked out of administration or test data.
--
-- What it does (non-destructive):
--   1. Adds `users.email_reverified_at` as a one-time marker.
--   2. Sets `email_verified = false` ONLY for legacy real accounts that have
--      never re-verified. It does NOT delete or modify any other data.
--   3. Adds `mark_my_email_verified()` which can only be called by an
--      authenticated user whose current JWT was issued by an email OTP
--      (`amr` contains method = 'otp'). It sets `email_verified = true` and
--      stamps `email_reverified_at`.
--   4. Protects `email_verified` / `email_reverified_at` from direct client
--      updates, so the flag cannot be forged with a simple PostgREST request.
--
-- Safe to re-run: the backfill only touches rows where
-- `email_reverified_at is null`, and all statements are idempotent.
-- ============================================================================

alter table public.users
  add column if not exists email_reverified_at timestamptz;

-- One-time re-verification marker for accounts that were auto-confirmed
-- before email confirmation was enabled. Exempt:
--   * Super Admin (platform cannot be locked out)
--   * demo / seed accounts (fake @carbonplatform.test inboxes)
--   * rows already re-verified
do $$
begin
  -- Trusted maintenance write; this must bypass the forge-protection trigger.
  perform set_config('app.bypass_privilege_check', 'true', true);

  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'users'
      and column_name = 'is_demo_data'
  ) then
    execute $sql$
      update public.users u
      set email_verified = false,
          updated_at = now()
      where u.email_reverified_at is null
        and u.email_verified = true
        and u.role <> 'super_admin'
        and coalesce(u.is_demo_data, false) = false
        and coalesce(u.email, '') <> ''
        and lower(u.email) not like '%@carbonplatform.test'
    $sql$;
  else
    update public.users u
    set email_verified = false,
        updated_at = now()
    where u.email_reverified_at is null
      and u.email_verified = true
      and u.role <> 'super_admin'
      and coalesce(u.email, '') <> ''
      and lower(u.email) not like '%@carbonplatform.test';
  end if;

  perform set_config('app.bypass_privilege_check', 'false', true);
end $$;

-- Marks the current user's email as verified after a successful email OTP.
-- The `amr` check makes this a server-side proof: a session created only with
-- a password cannot flip the flag without going through an OTP.
create or replace function public.mark_my_email_verified()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_otp boolean := false;
  v_amr jsonb;
  v_session_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  -- Supabase versions differ: `amr` may be a single object or an array.
  v_amr := auth.jwt() -> 'amr';
  if jsonb_typeof(v_amr) = 'array' then
    select exists (
      select 1
      from jsonb_array_elements(v_amr) as e
      where e ->> 'method' = 'otp'
    ) into v_otp;
  elsif jsonb_typeof(v_amr) = 'object' then
    v_otp := (v_amr ->> 'method') = 'otp';
  end if;

  -- Fallback for tokens where `amr` is only stored on the auth session row.
  if not v_otp then
    begin
      v_session_id := nullif(auth.jwt() ->> 'session_id', '')::uuid;
    exception when others then
      v_session_id := null;
    end;

    if v_session_id is not null then
      select exists (
        select 1
        from auth.mfa_amr_claims c
        where c.session_id = v_session_id
          and c.authentication_method = 'otp'
      ) into v_otp;
    end if;
  end if;

  if not v_otp then
    raise exception 'Email OTP verification is required before marking the email verified';
  end if;

  -- The update below is a trusted server-side write; allow it through the
  -- privilege-escalation trigger for this transaction only.
  perform set_config('app.bypass_privilege_check', 'true', true);

  update public.users
  set email_verified = true,
      email_reverified_at = now(),
      updated_at = now()
  where id = auth.uid();

  if not found then
    raise exception 'User profile not found';
  end if;

  perform set_config('app.bypass_privilege_check', 'false', true);
end;
$$;

revoke all on function public.mark_my_email_verified() from public, anon;
grant execute on function public.mark_my_email_verified() to authenticated;

-- New accounts that complete the signup OTP should also record the marker.
-- (The existing handle_auth_user_confirmed trigger still sets email_verified.)
create or replace function public.handle_auth_user_confirmed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform set_config('app.bypass_privilege_check', 'true', true);

  update public.users
  set email_verified = new.email_confirmed_at is not null,
      email_reverified_at = case
        when new.email_confirmed_at is not null then coalesce(email_reverified_at, now())
        else email_reverified_at
      end,
      updated_at = now()
  where id = new.id;

  perform set_config('app.bypass_privilege_check', 'false', true);
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Forge protection: `email_verified` is governance data. Only the trusted
-- server-side paths above (or a Super Admin) can change it.
-- ---------------------------------------------------------------------------
create or replace function public.prevent_user_privilege_escalation()
returns trigger
language plpgsql
security definer
as $$
begin
  if coalesce(current_setting('app.bypass_privilege_check', true), 'false') = 'true'
     or public.current_user_role() = 'super_admin' then
    return new;
  end if;

  if new.role is distinct from old.role then
    raise exception 'Privilege escalation blocked: users cannot modify their own role';
  end if;
  if new.status is distinct from old.status then
    raise exception 'Privilege escalation blocked: users cannot modify account status';
  end if;
  if new.buyer_verified is distinct from old.buyer_verified then
    raise exception 'Privilege escalation blocked: users cannot self-verify buyer status';
  end if;
  if new.email_verified is distinct from old.email_verified then
    raise exception 'Privilege escalation blocked: email verification is server-controlled';
  end if;
  if new.email_reverified_at is distinct from old.email_reverified_at then
    raise exception 'Privilege escalation blocked: email verification is server-controlled';
  end if;
  if new.society_id is distinct from old.society_id
     and public.current_user_role() <> 'society_admin' then
    raise exception 'Society reassignment requires an authorized invite code or Super Admin';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_prevent_privilege_escalation on public.users;
create trigger trg_prevent_privilege_escalation
  before update on public.users
  for each row
  execute function public.prevent_user_privilege_escalation();
