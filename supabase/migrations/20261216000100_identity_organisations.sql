-- =========================================================
-- ARRLOT PLATFORM
-- MIGRATION 001
-- IDENTITY, ORGANISATIONS AND ACCESS CONTROL
-- =========================================================

begin;

-- =========================================================
-- 1. PRIVATE SCHEMA
-- =========================================================

create schema if not exists private;

revoke all on schema private from public;
grant usage on schema private to authenticated;

-- =========================================================
-- 2. COMMON UPDATED_AT FUNCTION
-- =========================================================

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- =========================================================
-- 3. USER PROFILES
-- =========================================================

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,

  full_name text,
  username text unique,
  avatar_url text,
  bio text,

  phone_number text,
  country_code text,

  account_status text not null default 'active'
    check (
      account_status in (
        'active',
        'restricted',
        'suspended',
        'deletion_pending'
      )
    ),

  onboarding_completed boolean not null default false,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

-- Automatically create a profile when a user registers.
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name)
  values (
    new.id,
    nullif(new.raw_user_meta_data ->> 'full_name', '')
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function private.handle_new_user();

-- =========================================================
-- 4. USER PREFERENCES
-- =========================================================

create table public.user_preferences (
  user_id uuid primary key
    references public.profiles(id) on delete cascade,

  preferred_language text not null default 'en',
  preferred_currency text not null default 'NGN',
  timezone text not null default 'Africa/Lagos',

  email_notifications boolean not null default true,
  push_notifications boolean not null default true,
  marketing_notifications boolean not null default false,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger user_preferences_updated_at
before update on public.user_preferences
for each row execute function public.set_updated_at();

-- =========================================================
-- 5. ORGANISATION TYPES
-- =========================================================

create table public.organisation_types (
  id smallint generated always as identity primary key,
  type_key text not null unique,
  display_name text not null,
  description text,
  created_at timestamptz not null default now()
);

insert into public.organisation_types (
  type_key,
  display_name,
  description
)
values
  (
    'organiser',
    'Event Organiser',
    'An organisation that creates and manages events.'
  ),
  (
    'service_partner',
    'Service Partner',
    'A business or provider offering event-related services.'
  ),
  (
    'community',
    'Community Organisation',
    'An organisation managing a community on Arrlot.'
  ),
  (
    'business',
    'Business',
    'A general business organisation.'
  );

-- =========================================================
-- 6. ORGANISATIONS
-- =========================================================

create table public.organisations (
  id uuid primary key default gen_random_uuid(),

  organisation_type_id smallint not null
    references public.organisation_types(id),

  name text not null,
  slug text not null unique,

  description text,
  logo_url text,
  cover_image_url text,

  email text,
  phone_number text,
  website_url text,

  country_code text,
  city text,
  address text,

  visibility text not null default 'private'
    check (visibility in ('public', 'private')),

  status text not null default 'draft'
    check (
      status in (
        'draft',
        'pending_verification',
        'active',
        'suspended',
        'closed'
      )
    ),

  verification_status text not null default 'unverified'
    check (
      verification_status in (
        'unverified',
        'pending',
        'verified',
        'rejected',
        'expired'
      )
    ),

  created_by uuid not null
    references public.profiles(id),

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index organisations_type_idx
on public.organisations(organisation_type_id);

create index organisations_status_idx
on public.organisations(status);

create index organisations_visibility_idx
on public.organisations(visibility);

create trigger organisations_updated_at
before update on public.organisations
for each row execute function public.set_updated_at();

-- =========================================================
-- 7. ORGANISATION ROLES
-- =========================================================

create table public.organisation_roles (
  id smallint generated always as identity primary key,

  role_key text not null unique,
  display_name text not null,
  description text,

  is_system_role boolean not null default true,

  created_at timestamptz not null default now()
);

insert into public.organisation_roles (
  role_key,
  display_name,
  description
)
values
  ('owner', 'Owner', 'Full control of the organisation.'),
  ('administrator', 'Administrator', 'Manages organisation operations.'),
  ('editor', 'Editor', 'Manages permitted organisation content.'),
  ('check_in_staff', 'Check-in Staff', 'Handles event admission operations.');

-- =========================================================
-- 8. ORGANISATION PERMISSIONS
-- =========================================================

create table public.organisation_permissions (
  id smallint generated always as identity primary key,

  permission_key text not null unique,
  description text
);

insert into public.organisation_permissions (
  permission_key,
  description
)
values
  ('organisation.view', 'View organisation workspace.'),
  ('organisation.update', 'Update organisation details.'),
  ('organisation.manage_members', 'Manage organisation membership.'),
  ('organisation.manage_roles', 'Manage organisation roles.'),
  ('organisation.close', 'Close the organisation.'),
  ('event.create', 'Create events.'),
  ('event.update', 'Update organisation events.'),
  ('event.publish', 'Publish organisation events.'),
  ('event.cancel', 'Cancel organisation events.'),
  ('event.check_in', 'Check in event attendees.'),
  ('finance.view', 'View permitted financial information.'),
  ('finance.manage', 'Manage permitted financial operations.'),
  ('analytics.view', 'View organisation analytics.');

-- =========================================================
-- 9. ROLE-PERMISSION MAPPING
-- =========================================================

create table public.organisation_role_permissions (
  role_id smallint not null
    references public.organisation_roles(id) on delete cascade,

  permission_id smallint not null
    references public.organisation_permissions(id) on delete cascade,

  primary key (role_id, permission_id)
);

-- Owner receives every organisation permission.
insert into public.organisation_role_permissions (
  role_id,
  permission_id
)
select r.id, p.id
from public.organisation_roles r
cross join public.organisation_permissions p
where r.role_key = 'owner';

-- Administrator receives operational permissions.
insert into public.organisation_role_permissions (
  role_id,
  permission_id
)
select r.id, p.id
from public.organisation_roles r
join public.organisation_permissions p
  on p.permission_key in (
    'organisation.view',
    'organisation.update',
    'organisation.manage_members',
    'event.create',
    'event.update',
    'event.publish',
    'event.cancel',
    'event.check_in',
    'finance.view',
    'analytics.view'
  )
where r.role_key = 'administrator';

-- Editor receives content-related permissions.
insert into public.organisation_role_permissions (
  role_id,
  permission_id
)
select r.id, p.id
from public.organisation_roles r
join public.organisation_permissions p
  on p.permission_key in (
    'organisation.view',
    'event.create',
    'event.update',
    'analytics.view'
  )
where r.role_key = 'editor';

-- Check-in staff receives admission permissions.
insert into public.organisation_role_permissions (
  role_id,
  permission_id
)
select r.id, p.id
from public.organisation_roles r
join public.organisation_permissions p
  on p.permission_key in (
    'organisation.view',
    'event.check_in'
  )
where r.role_key = 'check_in_staff';

-- =========================================================
-- 10. ORGANISATION MEMBERSHIPS
-- =========================================================

create table public.organisation_memberships (
  id uuid primary key default gen_random_uuid(),

  organisation_id uuid not null
    references public.organisations(id) on delete cascade,

  user_id uuid not null
    references public.profiles(id) on delete cascade,

  role_id smallint not null
    references public.organisation_roles(id),

  status text not null default 'active'
    check (
      status in (
        'invited',
        'active',
        'suspended',
        'removed'
      )
    ),

  invited_by uuid
    references public.profiles(id),

  joined_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  unique (organisation_id, user_id)
);

create index organisation_memberships_user_idx
on public.organisation_memberships(user_id);

create index organisation_memberships_org_idx
on public.organisation_memberships(organisation_id);

create trigger organisation_memberships_updated_at
before update on public.organisation_memberships
for each row execute function public.set_updated_at();

-- =========================================================
-- 11. ACCESS CONTROL HELPERS
-- =========================================================

create or replace function private.is_organisation_member(
  target_organisation_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organisation_memberships m
    where m.organisation_id = target_organisation_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
  );
$$;

create or replace function private.has_organisation_permission(
  target_organisation_id uuid,
  required_permission text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organisation_memberships m
    join public.organisation_role_permissions rp
      on rp.role_id = m.role_id
    join public.organisation_permissions p
      on p.id = rp.permission_id
    where m.organisation_id = target_organisation_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and p.permission_key = required_permission
  );
$$;

create or replace function private.is_organisation_owner(
  target_organisation_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organisation_memberships m
    join public.organisation_roles r
      on r.id = m.role_id
    where m.organisation_id = target_organisation_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and r.role_key = 'owner'
  );
$$;

revoke all on function private.is_organisation_member(uuid) from public;
revoke all on function private.has_organisation_permission(uuid, text) from public;
revoke all on function private.is_organisation_owner(uuid) from public;

grant execute on function private.is_organisation_member(uuid) to authenticated;
grant execute on function private.has_organisation_permission(uuid, text) to authenticated;
grant execute on function private.is_organisation_owner(uuid) to authenticated;

-- =========================================================
-- 12. ORGANISATION INVITATIONS
-- =========================================================

create table public.organisation_invitations (
  id uuid primary key default gen_random_uuid(),

  organisation_id uuid not null
    references public.organisations(id) on delete cascade,

  email text not null,

  role_id smallint not null
    references public.organisation_roles(id),

  invitation_token_hash text not null unique,

  status text not null default 'pending'
    check (
      status in (
        'pending',
        'accepted',
        'expired',
        'revoked'
      )
    ),

  invited_by uuid not null
    references public.profiles(id),

  expires_at timestamptz not null,

  accepted_at timestamptz,
  created_at timestamptz not null default now()
);

create index organisation_invitations_org_idx
on public.organisation_invitations(organisation_id);

-- =========================================================
-- 13. ORGANISATION VERIFICATION
-- =========================================================

create table public.organisation_verification_cases (
  id uuid primary key default gen_random_uuid(),

  organisation_id uuid not null
    references public.organisations(id) on delete cascade,

  status text not null default 'pending'
    check (
      status in (
        'pending',
        'under_review',
        'approved',
        'rejected',
        'more_information_required'
      )
    ),

  submitted_by uuid not null
    references public.profiles(id),

  reviewed_by uuid
    references public.profiles(id),

  reviewer_notes text,

  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create table public.organisation_verification_evidence (
  id uuid primary key default gen_random_uuid(),

  verification_case_id uuid not null
    references public.organisation_verification_cases(id)
    on delete cascade,

  evidence_type text not null,
  storage_path text not null,

  uploaded_by uuid not null
    references public.profiles(id),

  created_at timestamptz not null default now()
);

-- =========================================================
-- 14. AUDIT LOGS
-- =========================================================

create table public.audit_logs (
  id bigint generated always as identity primary key,

  actor_user_id uuid
    references public.profiles(id) on delete set null,

  organisation_id uuid
    references public.organisations(id) on delete set null,

  action text not null,
  resource_type text not null,
  resource_id text,

  metadata jsonb not null default '{}'::jsonb,

  created_at timestamptz not null default now()
);

create index audit_logs_org_idx
on public.audit_logs(organisation_id, created_at desc);

create index audit_logs_actor_idx
on public.audit_logs(actor_user_id, created_at desc);

-- =========================================================
-- 15. ENABLE ROW LEVEL SECURITY
-- =========================================================

alter table public.profiles enable row level security;
alter table public.user_preferences enable row level security;
alter table public.organisation_types enable row level security;
alter table public.organisations enable row level security;
alter table public.organisation_roles enable row level security;
alter table public.organisation_permissions enable row level security;
alter table public.organisation_role_permissions enable row level security;
alter table public.organisation_memberships enable row level security;
alter table public.organisation_invitations enable row level security;
alter table public.organisation_verification_cases enable row level security;
alter table public.organisation_verification_evidence enable row level security;
alter table public.audit_logs enable row level security;

-- =========================================================
-- 16. PROFILE POLICIES
-- =========================================================

create policy "Users can view their own profile"
on public.profiles
for select
to authenticated
using (id = (select auth.uid()));

create policy "Users can update their own profile"
on public.profiles
for update
to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

-- =========================================================
-- 17. USER PREFERENCES POLICIES
-- =========================================================

create policy "Users manage their own preferences"
on public.user_preferences
for all
to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- =========================================================
-- 18. REFERENCE DATA POLICIES
-- =========================================================

create policy "Authenticated users can read organisation types"
on public.organisation_types
for select
to authenticated
using (true);

create policy "Authenticated users can read organisation roles"
on public.organisation_roles
for select
to authenticated
using (true);

create policy "Authenticated users can read organisation permissions"
on public.organisation_permissions
for select
to authenticated
using (true);

create policy "Authenticated users can read role permissions"
on public.organisation_role_permissions
for select
to authenticated
using (true);

-- =========================================================
-- 19. ORGANISATION POLICIES
-- =========================================================

create policy "Users can view public active organisations"
on public.organisations
for select
to authenticated
using (
  (visibility = 'public' and status = 'active')
  or private.is_organisation_member(id)
);

create policy "Users can create organisations"
on public.organisations
for insert
to authenticated
with check (
  created_by = (select auth.uid())
  and status = 'draft'
);

create policy "Permitted members can update organisations"
on public.organisations
for update
to authenticated
using (
  private.has_organisation_permission(id, 'organisation.update')
)
with check (
  private.has_organisation_permission(id, 'organisation.update')
);

-- Organisation deletion is deliberately not exposed through
-- normal client access. A controlled closure workflow comes later.

-- =========================================================
-- 20. MEMBERSHIP POLICIES
-- =========================================================

create policy "Members can view their organisation roster"
on public.organisation_memberships
for select
to authenticated
using (
  user_id = (select auth.uid())
  or private.is_organisation_member(organisation_id)
);

create policy "Owners and administrators can add members"
on public.organisation_memberships
for insert
to authenticated
with check (
  private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
);

create policy "Owners and administrators can update memberships"
on public.organisation_memberships
for update
to authenticated
using (
  private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
)
with check (
  private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
);

-- No direct membership deletion policy.
-- Ownership transfer and removal workflows will be controlled.

-- =========================================================
-- 21. INVITATION POLICIES
-- =========================================================

create policy "Permitted members can view invitations"
on public.organisation_invitations
for select
to authenticated
using (
  private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
);

create policy "Permitted members can create invitations"
on public.organisation_invitations
for insert
to authenticated
with check (
  invited_by = (select auth.uid())
  and private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
);

create policy "Permitted members can update invitations"
on public.organisation_invitations
for update
to authenticated
using (
  private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
)
with check (
  private.has_organisation_permission(
    organisation_id,
    'organisation.manage_members'
  )
);

-- =========================================================
-- 22. VERIFICATION POLICIES
-- =========================================================

create policy "Organisation members can view verification cases"
on public.organisation_verification_cases
for select
to authenticated
using (
  private.is_organisation_member(organisation_id)
);

create policy "Organisation owners can submit verification"
on public.organisation_verification_cases
for insert
to authenticated
with check (
  submitted_by = (select auth.uid())
  and private.is_organisation_owner(organisation_id)
);

create policy "Organisation members can view verification evidence"
on public.organisation_verification_evidence
for select
to authenticated
using (
  exists (
    select 1
    from public.organisation_verification_cases vc
    where vc.id = verification_case_id
      and private.is_organisation_member(vc.organisation_id)
  )
);

create policy "Organisation owners can upload verification evidence"
on public.organisation_verification_evidence
for insert
to authenticated
with check (
  uploaded_by = (select auth.uid())
  and exists (
    select 1
    from public.organisation_verification_cases vc
    where vc.id = verification_case_id
      and private.is_organisation_owner(vc.organisation_id)
  )
);

-- Review and approval actions will be restricted to
-- platform verification permissions in a later migration.

-- =========================================================
-- 23. AUDIT LOG POLICIES
-- =========================================================

create policy "Organisation owners can view organisation audit logs"
on public.audit_logs
for select
to authenticated
using (
  organisation_id is not null
  and private.is_organisation_owner(organisation_id)
);

-- No client-side insert/update/delete policy.
-- Audit events will be written by trusted server functions.

-- =========================================================
-- 24. TABLE PRIVILEGES
-- =========================================================

grant select, update on public.profiles to authenticated;
grant select, insert, update on public.user_preferences to authenticated;

grant select on public.organisation_types to authenticated;
grant select on public.organisation_roles to authenticated;
grant select on public.organisation_permissions to authenticated;
grant select on public.organisation_role_permissions to authenticated;

grant select, insert, update on public.organisations to authenticated;

grant select, insert, update on public.organisation_memberships to authenticated;

grant select, insert, update on public.organisation_invitations to authenticated;

grant select, insert on public.organisation_verification_cases to authenticated;
grant select, insert on public.organisation_verification_evidence to authenticated;

grant select on public.audit_logs to authenticated;

-- =========================================================
-- COMPLETE
-- =========================================================

commit;