begin;

alter table public.users
  add column if not exists region text not null default '',
  add column if not exists jurisdiction_type text not null default 'society';
alter table public.societies
  add column if not exists region text not null default '',
  add column if not exists is_government_region boolean not null default false;
alter table public.pools add column if not exists archived_at timestamptz;
create index if not exists idx_societies_country_region
  on public.societies(country, region, status) where deleted_at is null;

create or replace function public.get_or_create_government_region(p_country text,p_region text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_id uuid;
begin
 if nullif(trim(p_country),'') is null or nullif(trim(p_region),'') is null then raise exception 'Country and region are required'; end if;
 perform pg_advisory_xact_lock(hashtext(lower(trim(p_country))||':'||lower(trim(p_region))));
 select id into v_id from public.societies where is_government_region and lower(country)=lower(trim(p_country)) and lower(region)=lower(trim(p_region)) and deleted_at is null limit 1;
 if v_id is null then
  insert into public.societies(name,city,region,country,invite_code,status,is_government_region)
  values('Government Area - '||trim(p_region),trim(p_region),trim(p_region),trim(p_country),'GOV-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)),'approved',true)
  returning id into v_id;
 end if;
 return v_id;
end $$;
revoke all on function public.get_or_create_government_region(text,text) from public,anon,authenticated;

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
  if v_username is not null and exists(select 1 from public.users where lower(username)=lower(v_username) and id<>new.id) then
    v_username := v_username || '_' || substr(new.id::text,1,6);
  end if;
  if v_role in ('resident','commercial') and new.raw_user_meta_data->>'jurisdiction_type'='government' then
   v_society:=public.get_or_create_government_region(coalesce(new.raw_user_meta_data->>'country','Pakistan'),new.raw_user_meta_data->>'region');
  end if;
  insert into public.users(id,username,name,email,phone,role,status,email_verified,organization_name,business_type,buyer_type,country,region,jurisdiction_type,society_id,address,contact_person,registration_completed)
  values(new.id,v_username,v_name,lower(new.email),coalesce(nullif(trim(new.raw_user_meta_data->>'phone'),''),new.phone,''),v_role,'active',new.email_confirmed_at is not null,coalesce(new.raw_user_meta_data->>'organization_name',''),coalesce(new.raw_user_meta_data->>'business_type',''),v_buyer_type,coalesce(nullif(new.raw_user_meta_data->>'country',''),'Pakistan'),coalesce(new.raw_user_meta_data->>'region',''),coalesce(new.raw_user_meta_data->>'jurisdiction_type','society'),v_society,coalesce(new.raw_user_meta_data->>'address',''),coalesce(new.raw_user_meta_data->>'contact_person',''),v_completed)
  on conflict(id) do nothing;
  return new;
end $$;

create or replace function public.complete_my_registration(
 p_name text,p_phone text default '',p_role text default 'resident',p_buyer_type text default 'individual',
 p_organization_name text default '',p_business_type text default '',p_country text default 'Pakistan',
 p_address text default '',p_contact_person text default '',p_region text default '',p_jurisdiction_type text default 'society')
returns public.users language plpgsql security definer set search_path=public as $$
declare v_row public.users%rowtype; v_society uuid;
begin
 if auth.uid() is null then raise exception 'Not authenticated'; end if;
 if p_role not in ('resident','commercial','carbon_credit_buyer') then raise exception 'Invalid role'; end if;
 if p_buyer_type not in ('individual','company','organization') then p_buyer_type:='individual'; end if;
 if p_jurisdiction_type not in ('society','government') then raise exception 'Invalid jurisdiction'; end if;
 if p_role in ('resident','commercial') and p_jurisdiction_type='government' then
  v_society:=public.get_or_create_government_region(p_country,p_region);
 end if;
 select * into v_row from public.users where id=auth.uid();
 if v_row.id is null then raise exception 'Profile not found'; end if;
 if v_row.registration_completed then raise exception 'Registration already completed'; end if;
 perform set_config('app.bypass_privilege_check','true',true);
 update public.users set name=nullif(trim(p_name),''),phone=coalesce(nullif(trim(p_phone),''),phone),role=p_role,buyer_type=p_buyer_type,
 organization_name=coalesce(nullif(trim(p_organization_name),''),organization_name),business_type=coalesce(nullif(trim(p_business_type),''),business_type),
 country=coalesce(nullif(trim(p_country),''),country),region=coalesce(nullif(trim(p_region),''),region),jurisdiction_type=p_jurisdiction_type,
 society_id=coalesce(v_society,society_id),
 address=coalesce(nullif(trim(p_address),''),address),contact_person=coalesce(nullif(trim(p_contact_person),''),contact_person),registration_completed=true,updated_at=now()
 where id=auth.uid() returning * into v_row;
 perform set_config('app.bypass_privilege_check','false',true);
 return v_row;
end $$;
revoke all on function public.complete_my_registration(text,text,text,text,text,text,text,text,text,text,text) from public;
grant execute on function public.complete_my_registration(text,text,text,text,text,text,text,text,text,text,text) to authenticated;

-- House rejection immediately excludes and marks its trees, while all rows/history remain.
create or replace function public.cascade_rejected_house_to_trees()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.verification_status='rejected' and old.verification_status is distinct from new.verification_status then
   update public.trees set verification_status='rejected',updated_at=now() where house_id=new.id and deleted_at is null;
   update public.tree_requests set status='rejected',officer_notes=coalesce(nullif(new.rejection_reason,''),'House rejected'),updated_at=now()
     where house_id=new.id and status not in ('approved','rejected');
 end if;
 return new;
end $$;
drop trigger if exists trg_reject_house_tree_cascade on public.houses;
create trigger trg_reject_house_tree_cascade after update of verification_status on public.houses for each row execute function public.cascade_rejected_house_to_trees();

-- Transfer history is retained; the unit/tree identities and carbon/credit history stay attached.
create table if not exists public.house_transfer_history(
 id uuid primary key default gen_random_uuid(),house_id uuid not null references public.houses(id),
 from_user_id uuid references public.users(id),to_user_id uuid not null references public.users(id),
 actor_id uuid not null references public.users(id),transferred_at timestamptz not null default now());
alter table public.house_transfer_history enable row level security;
drop policy if exists house_transfer_history_admin_select on public.house_transfer_history;
create policy house_transfer_history_admin_select on public.house_transfer_history for select to authenticated
 using ((select public.current_user_role()) in ('super_admin','society_admin') and (select public.current_user_is_active()));

create or replace function public.admin_transfer_house(p_house_id uuid,p_target_email text)
returns public.houses language plpgsql security definer set search_path=public as $$
declare v_actor public.users%rowtype; v_target public.users%rowtype; v_house public.houses%rowtype; v_old uuid;
begin
 select * into v_actor from public.users where id=auth.uid() and status='active';
 if v_actor.id is null or v_actor.role not in ('super_admin','society_admin') then raise exception 'Admin access required'; end if;
 select * into v_house from public.houses where id=p_house_id and deleted_at is null for update;
 if v_house.id is null then raise exception 'House not found'; end if;
 if v_actor.role='society_admin' and v_actor.society_id is distinct from v_house.society_id then raise exception 'Not authorized for this society'; end if;
 select * into v_target from public.users where lower(email)=lower(trim(p_target_email)) and role in ('resident','commercial') and status='active';
 if v_target.id is null then raise exception 'No active resident or commercial user found for that email'; end if;
 if v_target.society_id is distinct from v_house.society_id then raise exception 'The new owner must belong to the same society'; end if;
 select user_id into v_old from public.house_members where house_id=p_house_id order by created_at limit 1;
 insert into public.house_transfer_history(house_id,from_user_id,to_user_id,actor_id) values(p_house_id,v_old,v_target.id,auth.uid());
 delete from public.house_members where house_id=p_house_id;
 insert into public.house_members(house_id,user_id) values(p_house_id,v_target.id);
 update public.houses set owner_name=coalesce(nullif(v_target.organization_name,''),v_target.name),updated_at=now() where id=p_house_id returning * into v_house;
 insert into public.notifications(society_id,user_id,title,body,category,entity_id) values
 (v_house.society_id,v_target.id,'House transferred to you','House '||v_house.house_no||' and its trees are now linked to your account.','house_transfer',p_house_id::text);
 if v_old is not null and v_old<>v_target.id then
  insert into public.notifications(society_id,user_id,title,body,category,entity_id) values(v_house.society_id,v_old,'House transferred','House '||v_house.house_no||' was transferred to another customer.','house_transfer',p_house_id::text);
 end if;
 insert into public.audit_logs(user_id,action,entity,entity_id,details) values(auth.uid(),'transfer_house','house',p_house_id::text,jsonb_build_object('to_user',v_target.id,'email',lower(trim(p_target_email))));
 return v_house;
end $$;
revoke all on function public.admin_transfer_house(uuid,text) from public,anon;
grant execute on function public.admin_transfer_house(uuid,text) to authenticated;

create or replace function public.archive_pool(p_pool_id uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null or public.current_user_role()<>'super_admin' or not public.current_user_is_active() then raise exception 'Super Admin access required'; end if;
 update public.pools set archived_at=now(),updated_at=now() where id=p_pool_id and archived_at is null;
 if not found then raise exception 'Pool not found or already archived'; end if;
 insert into public.audit_logs(user_id,action,entity,entity_id,details) values(auth.uid(),'archive_pool','pool',p_pool_id::text,'{}'::jsonb);
end $$;
revoke all on function public.archive_pool(uuid) from public,anon;
grant execute on function public.archive_pool(uuid) to authenticated;

commit;
