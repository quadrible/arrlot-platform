begin;

-- Automatically assign the creator as the first organisation owner.
create or replace function private.assign_organisation_creator_as_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner_role_id smallint;
begin
  select id
  into owner_role_id
  from public.organisation_roles
  where role_key = 'owner';

  if owner_role_id is null then
    raise exception 'Organisation owner role is missing.';
  end if;

  insert into public.organisation_memberships (
    organisation_id,
    user_id,
    role_id,
    status,
    joined_at
  )
  values (
    new.id,
    new.created_by,
    owner_role_id,
    'active',
    now()
  );

  return new;
end;
$$;

create trigger organisation_creator_becomes_owner
after insert on public.organisations
for each row
execute function private.assign_organisation_creator_as_owner();


-- Protect ownership assignments and prevent removal of the last owner.
create or replace function private.protect_organisation_ownership()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner_role_id smallint;
  existing_owner_count integer;
  actor_is_owner boolean;
begin
  select id
  into owner_role_id
  from public.organisation_roles
  where role_key = 'owner';

  actor_is_owner := private.is_organisation_owner(
    old.organisation_id
  );

  if tg_op = 'INSERT' then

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

    if new.organisation_id <> old.organisation_id
       or new.user_id <> old.user_id then
      raise exception 'Membership identity cannot be changed.';
    end if;

    if new.role_id is distinct from old.role_id
       and not actor_is_owner then
      raise exception 'Only an organisation owner can change ownership roles.';
    end if;

    if old.role_id = owner_role_id
       and (
         new.role_id <> owner_role_id
         or new.status <> 'active'
       ) then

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

create trigger protect_organisation_ownership
before insert or update on public.organisation_memberships
for each row
execute function private.protect_organisation_ownership();

commit;