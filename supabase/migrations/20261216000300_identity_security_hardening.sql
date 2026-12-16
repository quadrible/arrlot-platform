
-- =========================================================
-- ARRLOT PLATFORM
-- MIGRATION 003
-- IDENTITY AND ORGANISATION SECURITY HARDENING
-- =========================================================

begin;

-- 1. Automatically create default preferences for new users.

create or replace function private.create_default_user_preferences()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_preferences (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

drop trigger if exists profiles_create_default_preferences
on public.profiles;

create trigger profiles_create_default_preferences
after insert on public.profiles
for each row
execute function private.create_default_user_preferences();

insert into public.user_preferences (user_id)
select p.id
from public.profiles p
on conflict (user_id) do nothing;


-- 2. Protect system-managed profile fields.

create or replace function private.protect_profile_system_fields()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id is distinct from old.id then
    raise exception 'Profile identity cannot be changed.';
  end if;

  if coalesce(auth.role(), '') <> 'service_role' then
    if new.account_status is distinct from old.account_status then
      raise exception 'Account status is managed by Arrlot administration.';
    end if;

    if new.onboarding_completed is distinct from old.onboarding_completed then
      raise exception 'Onboarding status is managed by an authorised Arrlot workflow.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_protect_system_fields
on public.profiles;

create trigger profiles_protect_system_fields
before update on public.profiles
for each row
execute function private.protect_profile_system_fields();


-- 3. Protect system-managed organisation fields.

create or replace function private.protect_organisation_system_fields()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id is distinct from old.id then
    raise exception 'Organisation identity cannot be changed.';
  end if;

  if new.created_by is distinct from old.created_by then
    raise exception 'Organisation creator cannot be changed directly.';
  end if;

  if new.organisation_type_id is distinct from old.organisation_type_id then
    raise exception 'Organisation type cannot be changed after creation.';
  end if;

  if coalesce(auth.role(), '') <> 'service_role'
     and (
       new.status is distinct from old.status
       or new.verification_status is distinct from old.verification_status
     ) then
    raise exception 'Organisation status and verification are controlled by Arrlot workflows.';
  end if;

  return new;
end;
$$;

drop trigger if exists organisations_protect_system_fields
on public.organisations;

create trigger organisations_protect_system_fields
before update on public.organisations
for each row
execute function private.protect_organisation_system_fields();


-- 4. Harden organisation ownership protection.

create or replace function private.protect_organisation_ownership()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner_role_id smallint;
  existing_owner_count integer;
  actor_is_owner boolean := false;
begin
  select id
  into owner_role_id
  from public.organisation_roles
  where role_key = 'owner';

  if owner_role_id is null then
    raise exception 'Organisation owner role is missing.';
  end if;

  if tg_op = 'INSERT' then
    actor_is_owner := private.is_organisation_owner(new.organisation_id);

    if new.role_id = owner_role_id
       and not (
         new.user_id = (select auth.uid())
         and exists (
           select 1
           from public.organisations o
           where o.id = new.organisation_id
             and o.created_by = new.user_id
         )
       )
       and not actor_is_owner then
      raise exception 'Only an organisation owner can assign ownership.';
    end if;

    return new;
  end if;

  if tg_op = 'UPDATE' then
    actor_is_owner := private.is_organisation_owner(old.organisation_id);

    if new.organisation_id is distinct from old.organisation_id
       or new.user_id is distinct from old.user_id then
      raise exception 'Membership identity cannot be changed.';
    end if;

    if new.role_id is distinct from old.role_id
       and not actor_is_owner then
      raise exception 'Only an organisation owner can change membership roles.';
    end if;

    if old.role_id = owner_role_id
       and (
         new.role_id <> owner_role_id
         or new.status <> 'active'
       ) then

      perform 1
      from public.organisations o
      where o.id = old.organisation_id
      for update;

      select count(*)
      into existing_owner_count
      from public.organisation_memberships
      where organisation_id = old.organisation_id
        and role_id = owner_role_id
        and status = 'active';

      if existing_owner_count <= 1 then
        raise exception 'An organisation must retain at least one active owner.';
      end if;
    end if;

    return new;
  end if;

  return old;
end;
$$;


-- 5. Prevent direct client-side membership mutations.
-- Trusted server workflows will handle invitations, membership
-- creation, role changes and ownership transfers.

revoke insert, update, delete
on public.organisation_memberships
from anon, authenticated;

commit;

