begin;

alter table public.users
  add column if not exists district text not null default '',
  add column if not exists city text not null default '';

create index if not exists idx_societies_country_region_city
  on public.societies(country, region, city) where deleted_at is null;

create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_role text; v_name text; v_username text; v_buyer_type text; v_completed boolean; v_society uuid;
begin
  v_role := coalesce(new.raw_user_meta_data->>'role', 'resident');
  if v_role not in ('resident','commercial','carbon_credit_buyer') then v_role := 'resident'; end if;
  v_buyer_type := coalesce(new.raw_user_meta_data->>'buyer_type','individual');
  if v_buyer_type not in ('individual','company','organization') then v_buyer_type := 'individual'; end if;
  v_completed := new.raw_user_meta_data ? 'role';
  v_name := coalesce(nullif(trim(new.raw_user_meta_data->>'name'),''),nullif(trim(new.raw_user_meta_data->>'full_name'),''),split_part(coalesce(new.email,''),'@',1));
  v_username := coalesce(nullif(trim(new.raw_user_meta_data->>'username'),''),nullif(split_part(coalesce(new.email,''),'@',1),''));
  if v_username is not null and exists(select 1 from public.users where lower(username)=lower(v_username) and id<>new.id) then v_username:=v_username||'_'||substr(new.id::text,1,6); end if;
  if v_role in ('resident','commercial') and new.raw_user_meta_data->>'jurisdiction_type'='government' then
    v_society:=public.get_or_create_government_region(coalesce(new.raw_user_meta_data->>'country','Pakistan'),new.raw_user_meta_data->>'region');
  end if;
  insert into public.users(id,username,name,email,phone,role,status,email_verified,organization_name,business_type,buyer_type,country,region,district,city,jurisdiction_type,society_id,address,contact_person,registration_completed)
  values(new.id,v_username,v_name,lower(new.email),coalesce(nullif(trim(new.raw_user_meta_data->>'phone'),''),new.phone,''),v_role,'active',new.email_confirmed_at is not null,coalesce(new.raw_user_meta_data->>'organization_name',''),coalesce(new.raw_user_meta_data->>'business_type',''),v_buyer_type,coalesce(nullif(new.raw_user_meta_data->>'country',''),'Pakistan'),coalesce(new.raw_user_meta_data->>'region',''),coalesce(new.raw_user_meta_data->>'district',''),coalesce(new.raw_user_meta_data->>'city',''),coalesce(new.raw_user_meta_data->>'jurisdiction_type','society'),v_society,coalesce(new.raw_user_meta_data->>'address',''),coalesce(new.raw_user_meta_data->>'contact_person',''),v_completed)
  on conflict(id) do nothing;
  return new;
end $$;

create or replace function public.complete_my_registration(
 p_name text,p_phone text default '',p_role text default 'resident',p_buyer_type text default 'individual',
 p_organization_name text default '',p_business_type text default '',p_country text default 'Pakistan',
 p_address text default '',p_contact_person text default '',p_region text default '',p_jurisdiction_type text default 'society',
 p_district text default '',p_city text default '')
returns public.users language plpgsql security definer set search_path=public as $$
declare v_row public.users%rowtype; v_society uuid;
begin
 if auth.uid() is null then raise exception 'Not authenticated'; end if;
 if p_role not in ('resident','commercial','carbon_credit_buyer') then raise exception 'Invalid role'; end if;
 if p_buyer_type not in ('individual','company','organization') then p_buyer_type:='individual'; end if;
 if p_jurisdiction_type not in ('society','government') then raise exception 'Invalid jurisdiction'; end if;
 if p_role in ('resident','commercial') and p_jurisdiction_type='government' then v_society:=public.get_or_create_government_region(p_country,p_region); end if;
 select * into v_row from public.users where id=auth.uid();
 if v_row.id is null then raise exception 'Profile not found'; end if;
 if v_row.registration_completed then raise exception 'Registration already completed'; end if;
 perform set_config('app.bypass_privilege_check','true',true);
 update public.users set name=nullif(trim(p_name),''),phone=coalesce(nullif(trim(p_phone),''),phone),role=p_role,buyer_type=p_buyer_type,
 organization_name=coalesce(nullif(trim(p_organization_name),''),organization_name),business_type=coalesce(nullif(trim(p_business_type),''),business_type),
 country=coalesce(nullif(trim(p_country),''),country),region=coalesce(nullif(trim(p_region),''),region),district=coalesce(nullif(trim(p_district),''),district),city=coalesce(nullif(trim(p_city),''),city),jurisdiction_type=p_jurisdiction_type,
 society_id=coalesce(v_society,society_id),address=coalesce(nullif(trim(p_address),''),address),contact_person=coalesce(nullif(trim(p_contact_person),''),contact_person),registration_completed=true,updated_at=now()
 where id=auth.uid() returning * into v_row;
 perform set_config('app.bypass_privilege_check','false',true);
 return v_row;
end $$;
revoke all on function public.complete_my_registration(text,text,text,text,text,text,text,text,text,text,text,text,text) from public;
grant execute on function public.complete_my_registration(text,text,text,text,text,text,text,text,text,text,text,text,text) to authenticated;

commit;
