-- ============================================================================
-- Self sign-up repair: guaranteed public profile for every Auth user
-- Project: zegvgjphmbualvseubwa (applied 2026-12-08)
-- Idempotent. Safe to re-run.
--
-- Symptom: "Cloud provision error" on sign-up, and new accounts could not log
-- in. Two causes:
--   1. Supabase Auth "Confirm email" was ON, so /auth/v1/signup returned no
--      session and login failed until the email was confirmed.
--   2. No trigger created the matching public.users row, so the app could not
--      resolve a role/society and staff provisioning could orphan Auth users.
--
-- Project setting changed separately in the dashboard:
--   Authentication -> Sign In / Providers -> Confirm email = OFF
--   (Authentication -> Users -> "Allow new users to sign up" stays ON)
-- ============================================================================

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_name text;
  v_username text;
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'resident');
  if v_role not in ('resident', 'carbon_credit_buyer') then
    v_role := 'resident';
  end if;

  v_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
    split_part(coalesce(new.email, ''), '@', 1)
  );
  v_username := nullif(trim(new.raw_user_meta_data->>'username'), '');
  if v_username is null then
    v_username := nullif(split_part(coalesce(new.email, ''), '@', 1), '');
  end if;
  if v_username is not null and exists (
    select 1 from public.users
    where lower(username) = lower(v_username) and id <> new.id
  ) then
    v_username := v_username || '_' || substr(new.id::text, 1, 6);
  end if;

  insert into public.users (
    id, username, name, email, phone, role, status, email_verified, buyer_type
  ) values (
    new.id,
    v_username,
    v_name,
    lower(new.email),
    coalesce(new.phone, ''),
    v_role,
    'active',
    new.email_confirmed_at is not null,
    'individual'
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.handle_auth_user_confirmed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.users
  set email_verified = new.email_confirmed_at is not null,
      updated_at = now()
  where id = new.id;
  return new;
end;
$$;

drop trigger if exists on_auth_user_confirmed on auth.users;
create trigger on_auth_user_confirmed
after update of email_confirmed_at on auth.users
for each row execute function public.handle_auth_user_confirmed();

-- Repair any Auth user created before the trigger existed.
insert into public.users (
  id, name, email, phone, role, status, email_verified, buyer_type
)
select
  u.id,
  coalesce(
    nullif(trim(u.raw_user_meta_data->>'name'), ''),
    split_part(coalesce(u.email, ''), '@', 1)
  ),
  lower(u.email),
  coalesce(u.phone, ''),
  case
    when u.raw_user_meta_data->>'role' in ('resident', 'carbon_credit_buyer')
      then u.raw_user_meta_data->>'role'
    else 'resident'
  end,
  'active',
  u.email_confirmed_at is not null,
  'individual'
from auth.users u
left join public.users p on p.id = u.id
where p.id is null
on conflict (id) do nothing;

select 'ok' as result;
