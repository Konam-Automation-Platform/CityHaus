-- CityHaus I-2: trusted, transactional shared review-queue operations.
-- These RPCs are callable only by the service role from authenticated Edge Functions.
-- They do not grant table access or authorize staff roles by themselves.
-- The Edge Function MUST perform a fresh Auth getUser() + role/profile check first.

create or replace function public.cityhaus_claim_review_case(
  p_case_type text,
  p_case_id uuid,
  p_actor_profile_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_changed_id uuid;
  v_now timestamptz := clock_timestamp();
begin
  if p_case_type is null or p_case_type not in ('property', 'verification', 'report')
     or p_case_id is null or p_actor_profile_id is null then
    raise exception 'Invalid review claim request' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.profiles
     where id = p_actor_profile_id and account_status = 'active'
  ) then
    raise exception 'Active staff profile required' using errcode = '42501';
  end if;

  -- Direct case subjects cannot claim their own review case.
  if p_case_type = 'property' and exists (
    select 1
      from public.properties p
      join public.provider_profiles pp on pp.id = p.provider_profile_id
     where p.id = p_case_id and pp.profile_id = p_actor_profile_id
  ) then
    return false;
  elsif p_case_type = 'verification' and exists (
    select 1
      from public.verification_records vr
      join public.provider_profiles pp on pp.id = vr.provider_profile_id
     where vr.id = p_case_id and pp.profile_id = p_actor_profile_id
  ) then
    return false;
  elsif p_case_type = 'report' and exists (
    select 1
      from public.reports r
      left join public.properties p on p.id = r.property_id
      left join public.provider_profiles property_owner on property_owner.id = p.provider_profile_id
      left join public.provider_profiles reported_provider on reported_provider.id = r.provider_profile_id
     where r.id = p_case_id
       and (
         r.reporter_profile_id = p_actor_profile_id
         or property_owner.profile_id = p_actor_profile_id
         or reported_provider.profile_id = p_actor_profile_id
       )
  ) then
    return false;
  end if;

  if p_case_type = 'property' then
    update public.properties
       set assigned_to_profile_id = p_actor_profile_id, assigned_at = v_now
     where id = p_case_id
       and moderation_status = 'submitted'
       and assigned_to_profile_id is null
    returning id into v_changed_id;
  elsif p_case_type = 'verification' then
    update public.verification_records
       set assigned_to_profile_id = p_actor_profile_id, assigned_at = v_now
     where id = p_case_id
       and status in ('pending', 'action_required')
       and assigned_to_profile_id is null
    returning id into v_changed_id;
  else
    update public.reports
       set assigned_to_profile_id = p_actor_profile_id, assigned_at = v_now
     where id = p_case_id
       and status in ('new', 'under_review', 'action_required')
       and assigned_to_profile_id is null
    returning id into v_changed_id;
  end if;

  if v_changed_id is null then
    return false;
  end if;

  insert into public.admin_audit_logs (
    actor_profile_id, action, target_type, target_id, context
  ) values (
    p_actor_profile_id, 'review_case_claimed', p_case_type, p_case_id,
    jsonb_build_object('event', 'claim')
  );

  return true;
end;
$$;

create or replace function public.cityhaus_release_review_case(
  p_case_type text,
  p_case_id uuid,
  p_actor_profile_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_changed_id uuid;
begin
  if p_case_type is null or p_case_type not in ('property', 'verification', 'report')
     or p_case_id is null or p_actor_profile_id is null then
    raise exception 'Invalid review release request' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.profiles
     where id = p_actor_profile_id and account_status = 'active'
  ) then
    raise exception 'Active staff profile required' using errcode = '42501';
  end if;

  if p_case_type = 'property' then
    update public.properties
       set assigned_to_profile_id = null, assigned_at = null
     where id = p_case_id
       and moderation_status = 'submitted'
       and assigned_to_profile_id = p_actor_profile_id
    returning id into v_changed_id;
  elsif p_case_type = 'verification' then
    update public.verification_records
       set assigned_to_profile_id = null, assigned_at = null
     where id = p_case_id
       and status in ('pending', 'action_required')
       and assigned_to_profile_id = p_actor_profile_id
    returning id into v_changed_id;
  else
    update public.reports
       set assigned_to_profile_id = null, assigned_at = null
     where id = p_case_id
       and status in ('new', 'under_review', 'action_required')
       and assigned_to_profile_id = p_actor_profile_id
    returning id into v_changed_id;
  end if;

  if v_changed_id is null then
    return false;
  end if;

  insert into public.admin_audit_logs (
    actor_profile_id, action, target_type, target_id, context
  ) values (
    p_actor_profile_id, 'review_case_released', p_case_type, p_case_id,
    jsonb_build_object('event', 'release')
  );

  return true;
end;
$$;

create or replace function public.cityhaus_admin_force_release_review_case(
  p_case_type text,
  p_case_id uuid,
  p_actor_profile_id uuid,
  p_reason text
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_changed_id uuid;
  v_clean_reason text := btrim(coalesce(p_reason, ''));
begin
  if p_case_type is null or p_case_type not in ('property', 'verification', 'report')
     or p_case_id is null or p_actor_profile_id is null
     or length(v_clean_reason) = 0 or length(v_clean_reason) > 1000 then
    raise exception 'Invalid administrator recovery request' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.profiles
     where id = p_actor_profile_id and account_status = 'active'
  ) then
    raise exception 'Active administrator profile required' using errcode = '42501';
  end if;

  if p_case_type = 'property' then
    update public.properties
       set assigned_to_profile_id = null, assigned_at = null
     where id = p_case_id
       and moderation_status = 'submitted'
       and assigned_to_profile_id is not null
    returning id into v_changed_id;
  elsif p_case_type = 'verification' then
    update public.verification_records
       set assigned_to_profile_id = null, assigned_at = null
     where id = p_case_id
       and status in ('pending', 'action_required')
       and assigned_to_profile_id is not null
    returning id into v_changed_id;
  else
    update public.reports
       set assigned_to_profile_id = null, assigned_at = null
     where id = p_case_id
       and status in ('new', 'under_review', 'action_required')
       and assigned_to_profile_id is not null
    returning id into v_changed_id;
  end if;

  if v_changed_id is null then
    return false;
  end if;

  insert into public.admin_audit_logs (
    actor_profile_id, action, target_type, target_id, context
  ) values (
    p_actor_profile_id, 'review_case_force_released', p_case_type, p_case_id,
    jsonb_build_object('reason', v_clean_reason)
  );

  return true;
end;
$$;

revoke all on function public.cityhaus_claim_review_case(text, uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.cityhaus_release_review_case(text, uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.cityhaus_admin_force_release_review_case(text, uuid, uuid, text)
  from public, anon, authenticated;

grant execute on function public.cityhaus_claim_review_case(text, uuid, uuid) to service_role;
grant execute on function public.cityhaus_release_review_case(text, uuid, uuid) to service_role;
grant execute on function public.cityhaus_admin_force_release_review_case(text, uuid, uuid, text) to service_role;

comment on function public.cityhaus_claim_review_case(text, uuid, uuid) is
  'Atomic first-claim-wins operation for an eligible shared review case; invoke only after fresh moderator authorization.';
comment on function public.cityhaus_release_review_case(text, uuid, uuid) is
  'Releases only the active caller own claim on an eligible review case; invoke only after fresh moderator authorization.';
comment on function public.cityhaus_admin_force_release_review_case(text, uuid, uuid, text) is
  'Returns an eligible stalled claim to its shared queue with a mandatory audited reason; invoke only after fresh administrator authorization.';
