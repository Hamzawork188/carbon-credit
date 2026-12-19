begin;

create or replace function public.is_username_available(p_username text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select trim(coalesce(p_username, '')) ~ '^[A-Za-z0-9._]{3,30}$'
    and not exists (
      select 1
      from public.users u
      where lower(u.username) = lower(trim(p_username))
        and (auth.uid() is null or u.id <> auth.uid())
    );
$$;
revoke all on function public.is_username_available(text) from public;
grant execute on function public.is_username_available(text) to anon, authenticated;

create or replace function public.set_registration_username(p_username text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if trim(coalesce(p_username, '')) !~ '^[A-Za-z0-9._]{3,30}$' then
    raise exception 'Username must contain 3 to 30 letters, numbers, dots or underscores';
  end if;
  if exists (
    select 1 from public.users u
    where lower(u.username) = lower(trim(p_username))
      and u.id <> auth.uid()
  ) then
    raise exception 'That username is already taken';
  end if;
  update public.users
  set username = trim(p_username), updated_at = now()
  where id = auth.uid() and registration_completed = false;
  if not found then
    raise exception 'Registration is already complete or profile is unavailable';
  end if;
end;
$$;
revoke all on function public.set_registration_username(text) from public;
grant execute on function public.set_registration_username(text) to authenticated;

commit;
