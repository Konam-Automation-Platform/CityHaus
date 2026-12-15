-- CityHaus I-3: narrowly allowlisted public discovery RPCs.
-- No direct anonymous/authenticated base-table access is granted.
-- Public eligibility is centralized here and reused for list and detail.

create index if not exists verification_records_latest_terminal_idx
  on public.verification_records (provider_profile_id, reviewed_at desc, id desc)
  where status in ('verified', 'rejected', 'expired') and reviewed_at is not null;

create or replace function public.cityhaus_public_listings(
  p_location_id uuid default null,
  p_property_type text default null,
  p_amenity_ids uuid[] default null,
  p_limit integer default 24,
  p_offset integer default 0
)
returns setof jsonb
language sql
stable
security definer
set search_path = pg_catalog
as $$
  with eligible as (
    select
      p.id,
      p.provider_profile_id,
      p.location_id,
      p.locality_label,
      p.title,
      p.description,
      p.property_type,
      p.price_amount,
      p.currency_code,
      p.pricing_basis,
      p.capacity,
      p.availability_notes,
      p.created_at,
      pp.public_display_name,
      pp.public_description,
      pp.public_email,
      pp.public_phone,
      pp.public_whatsapp,
      l.name as location_name
    from public.properties p
    join public.provider_profiles pp on pp.id = p.provider_profile_id
    join public.profiles pr on pr.id = pp.profile_id
    join public.locations l on l.id = p.location_id and l.is_active
    left join lateral (
      select vr.status
      from public.verification_records vr
      where vr.provider_profile_id = pp.id
        and vr.status in ('verified', 'rejected', 'expired')
        and vr.reviewed_at is not null
      order by vr.reviewed_at desc, vr.id desc
      limit 1
    ) latest_verification on true
    where p.moderation_status = 'approved'
      and p.publication_status = 'active'
      and pr.account_status = 'active'
      and latest_verification.status = 'verified'
      and (p_location_id is null or p.location_id = p_location_id)
      and (p_property_type is null or p.property_type = p_property_type)
      and (
        p_amenity_ids is null
        or cardinality(p_amenity_ids) = 0
        or (
          select count(distinct pa.amenity_id)
          from public.property_amenities pa
          join public.amenities a on a.id = pa.amenity_id and a.is_active
          where pa.property_id = p.id
            and pa.amenity_id = any(p_amenity_ids)
        ) = cardinality(p_amenity_ids)
      )
    order by p.created_at desc, p.id
    limit greatest(1, least(coalesce(p_limit, 24), 50))
    offset greatest(0, least(coalesce(p_offset, 0), 10000))
  )
  select jsonb_build_object(
    'id', e.id,
    'title', e.title,
    'description', e.description,
    'property_type', e.property_type,
    'locality', e.locality_label,
    'location', e.location_name,
    'capacity', e.capacity,
    'price_amount', e.price_amount,
    'currency_code', e.currency_code,
    'pricing_basis', e.pricing_basis,
    'availability_notes', e.availability_notes,
    'provider', jsonb_strip_nulls(jsonb_build_object(
      'display_name', e.public_display_name,
      'description', e.public_description,
      'email', e.public_email,
      'phone', e.public_phone,
      'whatsapp', e.public_whatsapp
    )),
    'images', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', pi.id,
        'storage_path', pi.storage_path,
        'alt_text', pi.alt_text,
        'display_order', pi.display_order,
        'is_primary', pi.is_primary
      ) order by pi.is_primary desc, pi.display_order, pi.id)
      from public.property_images pi
      where pi.property_id = e.id
    ), '[]'::jsonb),
    'amenities', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'slug', a.slug)
                       order by a.display_order, a.name)
      from public.property_amenities pa
      join public.amenities a on a.id = pa.amenity_id and a.is_active
      where pa.property_id = e.id
    ), '[]'::jsonb)
  )
  from eligible e
  order by e.created_at desc, e.id;
$$;

create or replace function public.cityhaus_public_listing_detail(p_property_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog
as $$
  with eligible as (
    select
      p.id, p.title, p.description, p.property_type, p.locality_label,
      p.capacity, p.price_amount, p.currency_code, p.pricing_basis,
      p.availability_notes, p.created_at,
      pp.public_display_name, pp.public_description,
      pp.public_email, pp.public_phone, pp.public_whatsapp,
      l.name as location_name
    from public.properties p
    join public.provider_profiles pp on pp.id = p.provider_profile_id
    join public.profiles pr on pr.id = pp.profile_id
    join public.locations l on l.id = p.location_id and l.is_active
    left join lateral (
      select vr.status
      from public.verification_records vr
      where vr.provider_profile_id = pp.id
        and vr.status in ('verified', 'rejected', 'expired')
        and vr.reviewed_at is not null
      order by vr.reviewed_at desc, vr.id desc
      limit 1
    ) latest_verification on true
    where p.id = p_property_id
      and p.moderation_status = 'approved'
      and p.publication_status = 'active'
      and pr.account_status = 'active'
      and latest_verification.status = 'verified'
  )
  select jsonb_build_object(
    'id', e.id,
    'title', e.title,
    'description', e.description,
    'property_type', e.property_type,
    'locality', e.locality_label,
    'location', e.location_name,
    'capacity', e.capacity,
    'price_amount', e.price_amount,
    'currency_code', e.currency_code,
    'pricing_basis', e.pricing_basis,
    'availability_notes', e.availability_notes,
    'provider', jsonb_strip_nulls(jsonb_build_object(
      'display_name', e.public_display_name,
      'description', e.public_description,
      'email', e.public_email,
      'phone', e.public_phone,
      'whatsapp', e.public_whatsapp
    )),
    'images', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', pi.id, 'storage_path', pi.storage_path, 'alt_text', pi.alt_text,
        'display_order', pi.display_order, 'is_primary', pi.is_primary
      ) order by pi.is_primary desc, pi.display_order, pi.id)
      from public.property_images pi where pi.property_id = e.id
    ), '[]'::jsonb),
    'amenities', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.name, 'slug', a.slug)
                       order by a.display_order, a.name)
      from public.property_amenities pa
      join public.amenities a on a.id = pa.amenity_id and a.is_active
      where pa.property_id = e.id
    ), '[]'::jsonb)
  )
  from eligible e
  limit 1;
$$;

create or replace function public.cityhaus_public_locations()
returns setof jsonb
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'id', l.id,
    'name', l.name,
    'location_type', l.location_type,
    'parent_location_id', l.parent_location_id
  )
  from public.locations l
  where l.is_active
  order by
    case l.location_type
      when 'province' then 1
      when 'district' then 2
      when 'llg' then 3
      when 'ward' then 4
      else 5
    end,
    l.name;
$$;

create or replace function public.cityhaus_public_amenities()
returns setof jsonb
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'id', a.id,
    'name', a.name,
    'slug', a.slug,
    'description', a.description
  )
  from public.amenities a
  where a.is_active
  order by a.display_order, a.name;
$$;

revoke all on function public.cityhaus_public_listings(uuid, text, uuid[], integer, integer)
  from public, anon, authenticated;
revoke all on function public.cityhaus_public_listing_detail(uuid)
  from public, anon, authenticated;
revoke all on function public.cityhaus_public_locations()
  from public, anon, authenticated;
revoke all on function public.cityhaus_public_amenities()
  from public, anon, authenticated;

grant execute on function public.cityhaus_public_listings(uuid, text, uuid[], integer, integer)
  to anon, authenticated;
grant execute on function public.cityhaus_public_listing_detail(uuid)
  to anon, authenticated;
grant execute on function public.cityhaus_public_locations()
  to anon, authenticated;
grant execute on function public.cityhaus_public_amenities()
  to anon, authenticated;

comment on function public.cityhaus_public_listings(uuid, text, uuid[], integer, integer) is
  'Allowlisted public listing search. Exposes only approved active properties with active providers and latest terminal verification=verified.';
comment on function public.cityhaus_public_listing_detail(uuid) is
  'Allowlisted public detail for one currently eligible listing.';
comment on function public.cityhaus_public_locations() is
  'Public active Papua New Guinea location catalogue; no private address fields.';
comment on function public.cityhaus_public_amenities() is
  'Public active amenity catalogue.';
