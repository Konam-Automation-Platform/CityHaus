-- CityHaus I-1 / Batch 1: core relational schema.
-- Local-only implementation draft. No hosted Supabase operation is performed.
-- Access remains closed: RLS is enabled and forced with no client policies/grants.
-- Public projections, policies, trusted operations, Storage and Auth configuration
-- are deliberately separate implementation batches.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;
revoke all on function private.set_updated_at() from public, anon, authenticated;

create or replace function private.reject_audit_log_mutation()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  raise exception 'admin_audit_logs is append-only';
end;
$$;
revoke all on function private.reject_audit_log_mutation() from public, anon, authenticated;

-- 1. profiles
create table public.profiles (
  id uuid primary key references auth.users(id) on delete restrict on update restrict,
  account_status text not null default 'active'
    constraint profiles_account_status_check
    check (account_status in ('active','suspended','closure_pending','closed')),
  display_name text not null,
  contact_email text,
  contact_phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  closed_at timestamptz,
  constraint profiles_closed_at_consistency_check
    check ((account_status = 'closed') = (closed_at is not null))
);

-- 2. provider_profiles
create table public.provider_profiles (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null unique
    references public.profiles(id) on delete restrict on update restrict,
  provider_type text not null
    constraint provider_profiles_provider_type_check
    check (provider_type in ('individual','business')),
  public_display_name text not null,
  public_description text,
  business_legal_name text,
  public_email text,
  public_phone text,
  public_whatsapp text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint provider_profiles_id_profile_id_unique unique (id, profile_id),
  constraint provider_profiles_id_type_unique unique (id, provider_type)
);

-- 3. locations
create table public.locations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  location_type text not null
    constraint locations_location_type_check
    check (location_type in ('province','district','llg','ward')),
  parent_location_id uuid
    references public.locations(id) on delete restrict on update restrict,
  country_code char(2) not null default 'PG'
    constraint locations_country_code_check check (country_code = 'PG'),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint locations_province_parent_check
    check (location_type <> 'province' or parent_location_id is null),
  constraint locations_non_province_parent_check
    check (location_type = 'province' or parent_location_id is not null)
);

create index locations_parent_type_active_idx
  on public.locations (parent_location_id, location_type, is_active);

-- Validate the Papua New Guinea administrative hierarchy. Strictly descending
-- parent types also make cycles impossible (province -> district -> llg -> ward).
create or replace function private.validate_location_hierarchy()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_expected_parent_type text;
  v_parent_type text;
  v_expected_child_type text;
begin
  v_expected_parent_type := case new.location_type
    when 'province' then null
    when 'district' then 'province'
    when 'llg' then 'district'
    when 'ward' then 'llg'
    else null
  end;

  if new.location_type = 'province' then
    if new.parent_location_id is not null then
      raise exception 'A province must be a root location'
        using errcode = '23514', constraint = 'locations_hierarchy_check';
    end if;
  else
    if new.parent_location_id is null then
      raise exception 'A % location must have a % parent',
        new.location_type, v_expected_parent_type
        using errcode = '23514', constraint = 'locations_hierarchy_check';
    end if;

    select parent.location_type
      into v_parent_type
      from public.locations as parent
     where parent.id = new.parent_location_id
     for share;

    if not found then
      raise exception 'Parent location does not exist'
        using errcode = '23503', constraint = 'locations_hierarchy_parent_fkey';
    end if;

    if v_parent_type is distinct from v_expected_parent_type then
      raise exception 'A % location must be parented by a %, not a %',
        new.location_type, v_expected_parent_type, v_parent_type
        using errcode = '23514', constraint = 'locations_hierarchy_check';
    end if;
  end if;

  -- Do not retype a parent while its existing children would become invalid.
  if tg_op = 'UPDATE' and new.location_type is distinct from old.location_type then
    v_expected_child_type := case new.location_type
      when 'province' then 'district'
      when 'district' then 'llg'
      when 'llg' then 'ward'
      when 'ward' then null
      else null
    end;

    perform 1
      from public.locations as child
     where child.parent_location_id = new.id
     for share;

    if exists (
      select 1
        from public.locations as child
       where child.parent_location_id = new.id
         and child.location_type is distinct from v_expected_child_type
    ) then
      raise exception 'Changing this location type would invalidate its children'
        using errcode = '23514', constraint = 'locations_hierarchy_children_check';
    end if;
  end if;

  return new;
end;
$$;
revoke all on function private.validate_location_hierarchy() from public, anon, authenticated;

create trigger locations_validate_hierarchy
before insert or update of location_type, parent_location_id
on public.locations
for each row execute function private.validate_location_hierarchy();


-- 4. properties
create table public.properties (
  id uuid primary key default gen_random_uuid(),
  provider_profile_id uuid not null
    references public.provider_profiles(id) on delete restrict on update restrict,
  location_id uuid not null
    references public.locations(id) on delete restrict on update restrict,
  locality_label text,
  address_text text,
  title text not null,
  description text not null,
  property_type text not null
    constraint properties_property_type_check
    check (property_type in (
      'hotel','guesthouse','lodge','resort','apartment','house',
      'private_room','hostel','homestay','campsite_eco_stay'
    )),
  latitude numeric(9,6),
  longitude numeric(9,6),
  price_amount numeric(12,2),
  currency_code char(3) not null default 'PGK'
    constraint properties_currency_code_check check (currency_code = 'PGK'),
  pricing_basis text not null
    constraint properties_pricing_basis_check
    check (pricing_basis in (
      'per_night','per_room_night','per_person_night','per_month','per_stay','quote_on_request'
    )),
  capacity integer not null
    constraint properties_capacity_positive_check check (capacity > 0),
  moderation_status text not null default 'draft'
    constraint properties_moderation_status_check
    check (moderation_status in ('draft','submitted','approved','rejected','suspended')),
  publication_status text not null default 'inactive'
    constraint properties_publication_status_check
    check (publication_status in ('active','inactive')),
  availability_notes text,
  check_in_instructions text,
  check_out_instructions text,
  operational_contact_instructions text,
  submitted_at timestamptz,
  reviewed_at timestamptz,
  reviewed_by uuid
    references public.profiles(id) on delete restrict on update restrict,
  assigned_to_profile_id uuid
    references public.profiles(id) on delete restrict on update restrict,
  assigned_at timestamptz,
  provider_visible_review_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint properties_coordinates_pair_check
    check ((latitude is null) = (longitude is null)),
  constraint properties_latitude_range_check
    check (latitude is null or latitude between -90 and 90),
  constraint properties_longitude_range_check
    check (longitude is null or longitude between -180 and 180),
  constraint properties_price_basis_consistency_check
    check (
      (pricing_basis = 'quote_on_request' and price_amount is null)
      or
      (pricing_basis <> 'quote_on_request' and price_amount is not null and price_amount > 0)
    ),
  constraint properties_review_actor_consistency_check
    check ((reviewed_at is null) = (reviewed_by is null)),
  constraint properties_review_assignment_pair_check
    check ((assigned_to_profile_id is null) = (assigned_at is null)),
  constraint properties_id_provider_profile_id_unique
    unique (id, provider_profile_id)
);

create index properties_provider_moderation_publication_idx
  on public.properties (provider_profile_id, moderation_status, publication_status);
create index properties_review_queue_idx
  on public.properties (moderation_status, assigned_to_profile_id, submitted_at desc)
  where moderation_status = 'submitted';
create index properties_location_moderation_publication_idx
  on public.properties (location_id, moderation_status, publication_status);
create index properties_type_moderation_publication_idx
  on public.properties (property_type, moderation_status, publication_status);

-- 5. property_images
create table public.property_images (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null
    references public.properties(id) on delete restrict on update restrict,
  storage_path text not null unique,
  alt_text text not null,
  display_order integer not null default 0
    constraint property_images_display_order_check check (display_order >= 0),
  is_primary boolean not null default false,
  created_at timestamptz not null default now()
);

create index property_images_property_order_idx
  on public.property_images (property_id, display_order);
create unique index property_images_one_primary_per_property_uidx
  on public.property_images (property_id) where is_primary;

-- 6. amenities
create table public.amenities (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  slug text not null unique
    constraint amenities_slug_format_check check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  description text,
  is_active boolean not null default true,
  display_order integer not null default 0
    constraint amenities_display_order_check check (display_order >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 7. property_amenities
create table public.property_amenities (
  property_id uuid not null
    references public.properties(id) on delete restrict on update restrict,
  amenity_id uuid not null
    references public.amenities(id) on delete restrict on update restrict,
  created_at timestamptz not null default now(),
  primary key (property_id, amenity_id)
);

create index property_amenities_amenity_property_idx
  on public.property_amenities (amenity_id, property_id);

-- 8. reservation_requests
create table public.reservation_requests (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null,
  provider_profile_id uuid not null,
  guest_name text not null,
  guest_email text,
  guest_phone text,
  check_in date not null,
  check_out date not null,
  guest_count integer not null
    constraint reservation_requests_guest_count_positive_check check (guest_count > 0),
  message text not null,
  status text not null default 'new'
    constraint reservation_requests_status_check
    check (status in ('new','viewed','responded','closed','spam')),
  provider_response text,
  response_by_profile_id uuid,
  responded_at timestamptz,
  guest_token_hash bytea not null unique,
  guest_token_expires_at timestamptz not null,
  guest_token_revoked_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint reservation_requests_property_provider_fk
    foreign key (property_id, provider_profile_id)
    references public.properties(id, provider_profile_id)
    on delete restrict on update restrict,
  constraint reservation_requests_response_provider_fk
    foreign key (provider_profile_id, response_by_profile_id)
    references public.provider_profiles(id, profile_id)
    on delete restrict on update restrict,
  constraint reservation_requests_contact_required_check
    check (guest_email is not null or guest_phone is not null),
  constraint reservation_requests_dates_check check (check_out > check_in),
  constraint reservation_requests_token_expiry_check
    check (guest_token_expires_at > created_at),
  constraint reservation_requests_response_fields_consistency_check
    check ((provider_response is not null) = (response_by_profile_id is not null)
       and (provider_response is not null) = (responded_at is not null)),
  constraint reservation_requests_responded_status_check
    check (status <> 'responded' or
      (provider_response is not null and response_by_profile_id is not null and responded_at is not null))
);

create index reservation_requests_provider_status_created_idx
  on public.reservation_requests (provider_profile_id, status, created_at desc);
create index reservation_requests_property_created_idx
  on public.reservation_requests (property_id, created_at desc);

-- 9. verification_records
create table public.verification_records (
  id uuid primary key default gen_random_uuid(),
  provider_profile_id uuid not null,
  verification_type text not null
    constraint verification_records_type_check
    check (verification_type in ('individual','business')),
  status text not null default 'pending'
    constraint verification_records_status_check
    check (status in ('pending','action_required','verified','rejected','expired')),
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid
    references public.profiles(id) on delete restrict on update restrict,
  assigned_to_profile_id uuid
    references public.profiles(id) on delete restrict on update restrict,
  assigned_at timestamptz,
  provider_feedback text,
  internal_reviewer_notes text,
  evidence_objects jsonb not null default '[]'::jsonb
    constraint verification_records_evidence_array_check
    check (jsonb_typeof(evidence_objects) = 'array' and jsonb_array_length(evidence_objects) <= 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint verification_records_provider_type_fk
    foreign key (provider_profile_id, verification_type)
    references public.provider_profiles(id, provider_type)
    on delete restrict on update restrict,
  constraint verification_records_review_actor_consistency_check
    check ((reviewed_at is null) = (reviewed_by is null)),
  constraint verification_records_review_assignment_pair_check
    check ((assigned_to_profile_id is null) = (assigned_at is null))
);

create index verification_records_provider_submitted_idx
  on public.verification_records (provider_profile_id, submitted_at desc);
create index verification_records_review_queue_idx
  on public.verification_records (status, assigned_to_profile_id, submitted_at desc)
  where status in ('pending','action_required');
create unique index verification_records_one_active_submission_uidx
  on public.verification_records (provider_profile_id)
  where status in ('pending','action_required');

-- 10. reports
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  property_id uuid
    references public.properties(id) on delete restrict on update restrict,
  provider_profile_id uuid
    references public.provider_profiles(id) on delete restrict on update restrict,
  reporter_profile_id uuid
    references public.profiles(id) on delete restrict on update restrict,
  reason_code text not null
    constraint reports_reason_code_check
    check (reason_code in (
      'false_or_misleading_listing','suspected_scam_or_fraud',
      'incorrect_pricing_or_availability','unsafe_or_unsuitable_accommodation',
      'inappropriate_content','provider_misconduct','other'
    )),
  explanation text,
  status text not null default 'new'
    constraint reports_status_check
    check (status in ('new','under_review','action_required','resolved','dismissed')),
  reviewed_by uuid
    references public.profiles(id) on delete restrict on update restrict,
  reviewed_at timestamptz,
  assigned_to_profile_id uuid
    references public.profiles(id) on delete restrict on update restrict,
  assigned_at timestamptz,
  internal_reviewer_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint reports_exactly_one_target_check
    check ((property_id is not null) <> (provider_profile_id is not null)),
  constraint reports_review_actor_consistency_check
    check ((reviewed_at is null) = (reviewed_by is null)),
  constraint reports_review_assignment_pair_check
    check ((assigned_to_profile_id is null) = (assigned_at is null))
);

create index reports_status_created_idx on public.reports (status, created_at desc);
create index reports_review_queue_idx
  on public.reports (status, assigned_to_profile_id, created_at desc)
  where status in ('new','under_review','action_required');
create index reports_property_status_idx on public.reports (property_id, status) where property_id is not null;
create index reports_provider_status_idx on public.reports (provider_profile_id, status) where provider_profile_id is not null;

-- 11. admin_audit_logs
create table public.admin_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_profile_id uuid not null
    references public.profiles(id) on delete restrict on update restrict,
  action text not null,
  target_type text not null,
  target_id uuid not null,
  context jsonb not null default '{}'::jsonb
    constraint admin_audit_logs_context_object_check
    check (jsonb_typeof(context) = 'object'),
  occurred_at timestamptz not null default now()
);

create index admin_audit_logs_actor_time_idx
  on public.admin_audit_logs (actor_profile_id, occurred_at desc);
create index admin_audit_logs_target_time_idx
  on public.admin_audit_logs (target_type, target_id, occurred_at desc);

create trigger admin_audit_logs_reject_update_delete
before update or delete on public.admin_audit_logs
for each row execute function private.reject_audit_log_mutation();

-- Trusted updated_at maintenance.
create trigger profiles_set_updated_at before update on public.profiles
for each row execute function private.set_updated_at();
create trigger provider_profiles_set_updated_at before update on public.provider_profiles
for each row execute function private.set_updated_at();
create trigger locations_set_updated_at before update on public.locations
for each row execute function private.set_updated_at();
create trigger properties_set_updated_at before update on public.properties
for each row execute function private.set_updated_at();
create trigger amenities_set_updated_at before update on public.amenities
for each row execute function private.set_updated_at();
create trigger reservation_requests_set_updated_at before update on public.reservation_requests
for each row execute function private.set_updated_at();
create trigger verification_records_set_updated_at before update on public.verification_records
for each row execute function private.set_updated_at();
create trigger reports_set_updated_at before update on public.reports
for each row execute function private.set_updated_at();

-- Lock down the core tables until their dedicated RLS/grant batch is reviewed.
revoke all on table
  public.profiles,
  public.provider_profiles,
  public.locations,
  public.properties,
  public.property_images,
  public.amenities,
  public.property_amenities,
  public.reservation_requests,
  public.verification_records,
  public.reports,
  public.admin_audit_logs
from anon, authenticated;

alter table public.profiles enable row level security;
alter table public.profiles force row level security;
alter table public.provider_profiles enable row level security;
alter table public.provider_profiles force row level security;
alter table public.locations enable row level security;
alter table public.locations force row level security;
alter table public.properties enable row level security;
alter table public.properties force row level security;
alter table public.property_images enable row level security;
alter table public.property_images force row level security;
alter table public.amenities enable row level security;
alter table public.amenities force row level security;
alter table public.property_amenities enable row level security;
alter table public.property_amenities force row level security;
alter table public.reservation_requests enable row level security;
alter table public.reservation_requests force row level security;
alter table public.verification_records enable row level security;
alter table public.verification_records force row level security;
alter table public.reports enable row level security;
alter table public.reports force row level security;
alter table public.admin_audit_logs enable row level security;
alter table public.admin_audit_logs force row level security;
