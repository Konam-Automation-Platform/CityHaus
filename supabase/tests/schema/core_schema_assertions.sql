-- CityHaus core-schema assertions against the disposable local Supabase database.
-- This file is run only against the disposable local CI database; never run against hosted projects.
\set ON_ERROR_STOP on

DO $$
DECLARE
  expected_tables text[] := ARRAY[
    'profiles','provider_profiles','locations','properties','property_images',
    'amenities','property_amenities','reservation_requests',
    'verification_records','reports','admin_audit_logs'
  ];
  actual_tables text[];
  all_public_tables text[];
  t text;
  p text;
  v_user uuid := gen_random_uuid();
  v_staff2 uuid := gen_random_uuid();
  v_staff3 uuid := gen_random_uuid();
  v_provider uuid := gen_random_uuid();
  v_property uuid := gen_random_uuid();
  v_location uuid := gen_random_uuid();
  v_district uuid := gen_random_uuid();
  v_llg uuid := gen_random_uuid();
  v_ward uuid := gen_random_uuid();
  v_image uuid := gen_random_uuid();
  v_amenity uuid := gen_random_uuid();
  v_audit uuid := gen_random_uuid();
  v_verification uuid;
  v_report uuid;
  v_claimed_rows integer;
  v_blocked boolean;
  v_rpc_result boolean;
  v_audit_reason text;
BEGIN
  SELECT array_agg(tablename::text ORDER BY tablename::text)
    INTO actual_tables
    FROM pg_tables
   WHERE schemaname = 'public'
     AND tablename = ANY(expected_tables);

  IF actual_tables IS DISTINCT FROM (
    SELECT array_agg(value ORDER BY value) FROM unnest(expected_tables) AS u(value)
  ) THEN
    RAISE EXCEPTION 'Expected all 11 CityHaus core tables; found %', actual_tables;
  END IF;

  SELECT array_agg(c.relname::text ORDER BY c.relname::text)
    INTO all_public_tables
    FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
   WHERE n.nspname='public'
     AND c.relkind IN ('r','p')
     AND NOT c.relispartition;

  IF all_public_tables IS DISTINCT FROM (
    SELECT array_agg(value ORDER BY value) FROM unnest(expected_tables) AS u(value)
  ) THEN
    RAISE EXCEPTION 'Public schema must contain exactly the 11 approved CityHaus tables; found %', all_public_tables;
  END IF;

  FOREACH t IN ARRAY expected_tables LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE n.nspname='public' AND c.relname=t
        AND c.relkind='r' AND c.relrowsecurity AND c.relforcerowsecurity
    ) THEN
      RAISE EXCEPTION 'RLS is not both enabled and forced on public.%', t;
    END IF;

    FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] LOOP
      IF has_table_privilege('anon', format('public.%I',t), p)
         OR has_table_privilege('authenticated', format('public.%I',t), p) THEN
        RAISE EXCEPTION 'API role unexpectedly has % privilege on public.%', p, t;
      END IF;
    END LOOP;

    IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename=t) THEN
      RAISE EXCEPTION 'Unexpected client policy exists on public.% in closed-schema batch', t;
    END IF;
  END LOOP;

  -- Confirm key relational constraints exist by their stable names.
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reservation_requests_dates_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reservation_requests_contact_required_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reservation_requests_response_fields_consistency_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reservation_requests_responded_status_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='properties_review_actor_consistency_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='verification_records_review_actor_consistency_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reports_review_actor_consistency_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reports_exactly_one_target_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='properties_review_assignment_pair_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='verification_records_review_assignment_pair_check')
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='reports_review_assignment_pair_check')
     OR NOT EXISTS (SELECT 1 FROM pg_class WHERE relname='properties_review_queue_idx')
     OR NOT EXISTS (SELECT 1 FROM pg_class WHERE relname='verification_records_review_queue_idx')
     OR NOT EXISTS (SELECT 1 FROM pg_class WHERE relname='reports_review_queue_idx')
     OR NOT EXISTS (SELECT 1 FROM pg_class WHERE relname='property_images_one_primary_per_property_uidx')
     OR NOT EXISTS (SELECT 1 FROM pg_class WHERE relname='verification_records_one_active_submission_uidx') THEN
    RAISE EXCEPTION 'One or more expected integrity constraints/indexes are missing';
  END IF;

  -- Minimal valid fixture for exercising actual constraints and triggers.
  INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data)
  VALUES (v_user, 'authenticated', 'authenticated',
          'schema-test-' || v_user || '@example.invalid', '{}'::jsonb, '{}'::jsonb);
  INSERT INTO public.profiles (id, display_name) VALUES (v_user, 'Schema Test');
  INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data)
  VALUES (v_staff2, 'authenticated', 'authenticated',
          'schema-test-staff2-' || v_staff2 || '@example.invalid', '{}'::jsonb, '{}'::jsonb);
  INSERT INTO public.profiles (id, display_name) VALUES (v_staff2, 'Schema Test Second Moderator');
  INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data)
  VALUES (v_staff3, 'authenticated', 'authenticated',
          'schema-test-staff3-' || v_staff3 || '@example.invalid', '{}'::jsonb, '{}'::jsonb);
  INSERT INTO public.profiles (id, display_name) VALUES (v_staff3, 'Schema Test Third Moderator');
  INSERT INTO public.provider_profiles (id, profile_id, provider_type, public_display_name)
  VALUES (v_provider, v_user, 'individual', 'Schema Test Provider');
  INSERT INTO public.locations (id, name, location_type, parent_location_id)
  VALUES (v_location, 'Schema Test Province', 'province', NULL);

  -- Valid Province -> District -> LLG -> Ward hierarchy is accepted.
  INSERT INTO public.locations (id, name, location_type, parent_location_id)
  VALUES (v_district, 'Schema Test District', 'district', v_location);
  INSERT INTO public.locations (id, name, location_type, parent_location_id)
  VALUES (v_llg, 'Schema Test LLG', 'llg', v_district);
  INSERT INTO public.locations (id, name, location_type, parent_location_id)
  VALUES (v_ward, 'Schema Test Ward', 'ward', v_llg);

  -- A child cannot skip an administrative level.
  v_blocked := false;
  BEGIN
    INSERT INTO public.locations (name, location_type, parent_location_id)
    VALUES ('Invalid LLG', 'llg', v_location);
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'LLG with Province parent was accepted'; END IF;

  -- A non-root administrative location cannot be parentless.
  v_blocked := false;
  BEGIN
    INSERT INTO public.locations (name, location_type, parent_location_id)
    VALUES ('Parentless District', 'district', NULL);
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Parentless District was accepted'; END IF;

  -- Retyping a parent cannot silently invalidate its existing descendants.
  v_blocked := false;
  BEGIN
    UPDATE public.locations
       SET location_type='province', parent_location_id=NULL
     WHERE id=v_district;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Retyping a parent with incompatible children was accepted'; END IF;

  INSERT INTO public.properties (
    id, provider_profile_id, location_id, title, description, property_type,
    price_amount, pricing_basis, capacity, moderation_status, submitted_at
  ) VALUES (
    v_property, v_provider, v_location, 'Schema Test Property',
    'Temporary test fixture', 'guesthouse', 100, 'per_night', 2, 'submitted', now()
  );

  -- A case claim is a paired profile/timestamp and the queue claim is first-writer-wins.
  v_blocked := false;
  BEGIN
    UPDATE public.properties SET assigned_at=now() WHERE id=v_property;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Property assignment timestamp without assignee was accepted'; END IF;
  v_blocked := false;
  BEGIN
    UPDATE public.properties SET assigned_to_profile_id=v_user WHERE id=v_property;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Property assignee without assignment timestamp was accepted'; END IF;

  UPDATE public.properties
     SET assigned_to_profile_id=v_user, assigned_at=now()
   WHERE id=v_property AND moderation_status='submitted' AND assigned_to_profile_id IS NULL;
  UPDATE public.properties
     SET assigned_to_profile_id=v_staff2, assigned_at=now()
   WHERE id=v_property AND moderation_status='submitted' AND assigned_to_profile_id IS NULL;
  GET DIAGNOSTICS v_claimed_rows = ROW_COUNT;
  IF v_claimed_rows <> 0 THEN RAISE EXCEPTION 'A second moderator claimed an already claimed property'; END IF;

  UPDATE public.properties
     SET assigned_to_profile_id=NULL, assigned_at=NULL
   WHERE id=v_property AND assigned_to_profile_id=v_staff2;
  GET DIAGNOSTICS v_claimed_rows = ROW_COUNT;
  IF v_claimed_rows <> 0 THEN RAISE EXCEPTION 'A non-claimant released another moderator''s property claim'; END IF;
  IF (SELECT assigned_to_profile_id FROM public.properties WHERE id=v_property) IS DISTINCT FROM v_user THEN
    RAISE EXCEPTION 'A non-claimant changed property claim ownership';
  END IF;

  UPDATE public.properties
     SET assigned_to_profile_id=NULL, assigned_at=NULL
   WHERE id=v_property AND assigned_to_profile_id=v_user;
  GET DIAGNOSTICS v_claimed_rows = ROW_COUNT;
  IF v_claimed_rows <> 1 THEN RAISE EXCEPTION 'Current assignee could not release property claim'; END IF;

  -- updated_at must be maintained by the trigger, not caller-supplied values.
  UPDATE public.profiles SET display_name='Schema Test Updated',
    updated_at='2000-01-01 00:00:00+00' WHERE id=v_user;
  IF (SELECT updated_at FROM public.profiles WHERE id=v_user) <> transaction_timestamp() THEN
    RAISE EXCEPTION 'profiles.updated_at trigger did not replace caller timestamp';
  END IF;

  -- Reservation date ordering and at-least-one-contact checks must reject invalid rows.
  v_blocked := false;
  BEGIN
    INSERT INTO public.reservation_requests (
      property_id, provider_profile_id, guest_name, check_in, check_out,
      guest_count, message, guest_token_hash, guest_token_expires_at
    ) VALUES (
      v_property, v_provider, 'No Contact', current_date, current_date + 1,
      1, 'invalid fixture', decode(repeat('ab', 32), 'hex'), now() + interval '1 day'
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Reservation without guest contact was accepted'; END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO public.reservation_requests (
      property_id, provider_profile_id, guest_name, guest_phone, check_in, check_out,
      guest_count, message, guest_token_hash, guest_token_expires_at
    ) VALUES (
      v_property, v_provider, 'Bad Dates', '+67570000000', current_date + 1, current_date,
      1, 'invalid fixture', decode(repeat('ab', 32), 'hex'), now() + interval '1 day'
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Reservation with check_out <= check_in was accepted'; END IF;

  -- Provider response content, actor and timestamp must be recorded together.
  v_blocked := false;
  BEGIN
    INSERT INTO public.reservation_requests (
      property_id, provider_profile_id, guest_name, guest_phone, check_in, check_out,
      guest_count, message, status, provider_response, guest_token_hash, guest_token_expires_at
    ) VALUES (
      v_property, v_provider, 'Partial Response', '+67570000000', current_date, current_date + 1,
      1, 'invalid fixture', 'responded', 'Please contact us', decode(repeat('cd', 32), 'hex'), now() + interval '1 day'
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Responded request without response actor/timestamp was accepted'; END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO public.reservation_requests (
      property_id, provider_profile_id, guest_name, guest_phone, check_in, check_out,
      guest_count, message, status, responded_at, guest_token_hash, guest_token_expires_at
    ) VALUES (
      v_property, v_provider, 'Partial Response', '+67570000000', current_date, current_date + 1,
      1, 'invalid fixture', 'viewed', now(), decode(repeat('ef', 32), 'hex'), now() + interval '1 day'
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Partial provider response metadata was accepted'; END IF;

  -- Review actor and timestamp metadata must be supplied together.
  v_blocked := false;
  BEGIN
    INSERT INTO public.properties (
      provider_profile_id, location_id, title, description, property_type,
      price_amount, pricing_basis, capacity, reviewed_at
    ) VALUES (
      v_provider, v_location, 'Unpaired Property Review', 'invalid fixture', 'guesthouse',
      100, 'per_night', 2, now()
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Property review timestamp without reviewer was accepted'; END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO public.verification_records (
      provider_profile_id, verification_type, status, reviewed_at
    ) VALUES (v_provider, 'individual', 'verified', now());
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Verification review timestamp without reviewer was accepted'; END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO public.reports (property_id, reason_code, reviewed_at)
    VALUES (v_property, 'other', now());
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Report review timestamp without reviewer was accepted'; END IF;

  -- Provider response, responding profile and response timestamp form one record.
  v_blocked := false;
  BEGIN
    INSERT INTO public.reservation_requests (
      property_id, provider_profile_id, guest_name, guest_phone,
      check_in, check_out, guest_count, message, guest_token_hash,
      guest_token_expires_at, provider_response
    ) VALUES (
      v_property, v_provider, 'Response Pair Test', '+67570000000',
      current_date, current_date + 1, 1, 'invalid fixture',
      decode(repeat('cd', 32), 'hex'), now() + interval '1 day', 'Please contact us'
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Unpaired reservation response metadata was accepted'; END IF;

  -- Exactly one report target is required.
  v_blocked := false;
  BEGIN
    INSERT INTO public.reports (reason_code, explanation)
    VALUES ('other', 'No target');
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Report without a target was accepted'; END IF;

  v_blocked := false;
  BEGIN
    INSERT INTO public.reports (property_id, provider_profile_id, reason_code)
    VALUES (v_property, v_provider, 'other');
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Report with two targets was accepted'; END IF;

  INSERT INTO public.reports (property_id, reason_code, status)
  VALUES (v_property, 'other', 'new') RETURNING id INTO v_report;
  v_blocked := false;
  BEGIN
    UPDATE public.reports SET assigned_at=now() WHERE id=v_report;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Report assignment timestamp without assignee was accepted'; END IF;
  v_blocked := false;
  BEGIN
    UPDATE public.reports SET assigned_to_profile_id=v_user WHERE id=v_report;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Report assignee without assignment timestamp was accepted'; END IF;
  UPDATE public.reports
     SET assigned_to_profile_id=v_user, assigned_at=now()
   WHERE id=v_report AND status='new' AND assigned_to_profile_id IS NULL;
  UPDATE public.reports
     SET assigned_to_profile_id=NULL, assigned_at=NULL
   WHERE id=v_report AND assigned_to_profile_id=v_user;

  -- At most one primary image per property.
  INSERT INTO public.property_images (id, property_id, storage_path, alt_text, is_primary)
  VALUES (v_image, v_property, 'schema-test/one.jpg', 'test image', true);
  v_blocked := false;
  BEGIN
    INSERT INTO public.property_images (property_id, storage_path, alt_text, is_primary)
    VALUES (v_property, 'schema-test/two.jpg', 'second test image', true);
  EXCEPTION WHEN unique_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Second primary image was accepted'; END IF;

  -- A priced listing must have a strictly positive non-NULL price.
  v_blocked := false;
  BEGIN
    INSERT INTO public.properties (
      provider_profile_id, location_id, title, description, property_type,
      price_amount, pricing_basis, capacity
    ) VALUES (
      v_provider, v_location, 'Missing Price', 'invalid fixture', 'guesthouse',
      NULL, 'per_night', 2
    );
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Priced property with NULL price was accepted'; END IF;

  -- Verification type must match the provider's registered type.
  v_blocked := false;
  BEGIN
    INSERT INTO public.verification_records (provider_profile_id, verification_type, status)
    VALUES (v_provider, 'business', 'pending');
  EXCEPTION WHEN foreign_key_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Mismatched provider/verification type was accepted'; END IF;

  -- Only one pending/action_required verification submission per provider.
  INSERT INTO public.verification_records (provider_profile_id, verification_type, status)
  VALUES (v_provider, 'individual', 'pending') RETURNING id INTO v_verification;

  v_blocked := false;
  BEGIN
    UPDATE public.verification_records SET assigned_at=now() WHERE id=v_verification;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Verification assignment timestamp without assignee was accepted'; END IF;
  v_blocked := false;
  BEGIN
    UPDATE public.verification_records SET assigned_to_profile_id=v_user WHERE id=v_verification;
  EXCEPTION WHEN check_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Verification assignee without assignment timestamp was accepted'; END IF;
  UPDATE public.verification_records
     SET assigned_to_profile_id=v_user, assigned_at=now()
   WHERE id=v_verification AND status='pending' AND assigned_to_profile_id IS NULL;
  UPDATE public.verification_records
     SET assigned_to_profile_id=NULL, assigned_at=NULL
   WHERE id=v_verification AND assigned_to_profile_id=v_user;
  v_blocked := false;
  BEGIN
    INSERT INTO public.verification_records (provider_profile_id, verification_type, status)
    VALUES (v_provider, 'individual', 'action_required');
  EXCEPTION WHEN unique_violation THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Second active verification submission was accepted'; END IF;

  -- Trusted queue RPCs are service-role-only; client roles cannot invoke them.
  IF has_function_privilege('anon', 'public.cityhaus_claim_review_case(text,uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.cityhaus_claim_review_case(text,uuid,uuid)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.cityhaus_claim_review_case(text,uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.cityhaus_release_review_case(text,uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.cityhaus_release_review_case(text,uuid,uuid)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.cityhaus_release_review_case(text,uuid,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.cityhaus_admin_force_release_review_case(text,uuid,uuid,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.cityhaus_admin_force_release_review_case(text,uuid,uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.cityhaus_admin_force_release_review_case(text,uuid,uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Review queue RPC execute grants are not service-role-only';
  END IF;

  -- A provider cannot claim their own property case.
  v_rpc_result := public.cityhaus_claim_review_case('property', v_property, v_user);
  IF v_rpc_result THEN RAISE EXCEPTION 'Property owner was allowed to claim their own review case'; END IF;

  -- First moderator claim wins; a competing moderator and non-claimant cannot release it.
  v_rpc_result := public.cityhaus_claim_review_case('property', v_property, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Eligible property claim failed'; END IF;
  v_rpc_result := public.cityhaus_claim_review_case('property', v_property, v_staff3);
  IF v_rpc_result THEN RAISE EXCEPTION 'Second moderator claimed an already claimed property'; END IF;
  v_rpc_result := public.cityhaus_release_review_case('property', v_property, v_staff3);
  IF v_rpc_result THEN RAISE EXCEPTION 'Non-claimant released another moderator property claim'; END IF;
  v_rpc_result := public.cityhaus_release_review_case('property', v_property, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Current claimant could not release property claim'; END IF;

  -- Administrator recovery returns a stalled eligible claim to the shared queue and audits the reason.
  v_rpc_result := public.cityhaus_claim_review_case('property', v_property, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Property could not be reclaimed for recovery test'; END IF;
  v_rpc_result := public.cityhaus_admin_force_release_review_case(
    'property', v_property, v_user, 'CI recovery test: stalled claim'
  );
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Administrator could not force-release stalled property claim'; END IF;
  SELECT context ->> 'reason' INTO v_audit_reason
    FROM public.admin_audit_logs
   WHERE action='review_case_force_released'
     AND target_type='property'
     AND target_id=v_property
   ORDER BY occurred_at DESC
   LIMIT 1;
  IF v_audit_reason IS DISTINCT FROM 'CI recovery test: stalled claim' THEN
    RAISE EXCEPTION 'Administrator force-release reason was not recorded in audit log';
  END IF;

  -- Verification and report queues use the same atomic claim/release protections.
  v_rpc_result := public.cityhaus_claim_review_case('verification', v_verification, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Eligible verification claim failed'; END IF;
  v_rpc_result := public.cityhaus_claim_review_case('verification', v_verification, v_staff3);
  IF v_rpc_result THEN RAISE EXCEPTION 'Second moderator claimed an already claimed verification'; END IF;
  v_rpc_result := public.cityhaus_release_review_case('verification', v_verification, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Verification claimant could not release own claim'; END IF;

  v_rpc_result := public.cityhaus_claim_review_case('report', v_report, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Eligible report claim failed'; END IF;
  v_rpc_result := public.cityhaus_claim_review_case('report', v_report, v_staff3);
  IF v_rpc_result THEN RAISE EXCEPTION 'Second moderator claimed an already claimed report'; END IF;
  v_rpc_result := public.cityhaus_release_review_case('report', v_report, v_staff2);
  IF NOT v_rpc_result THEN RAISE EXCEPTION 'Report claimant could not release own claim'; END IF;

  v_rpc_result := public.cityhaus_claim_review_case('property', v_report, v_staff2);
  IF v_rpc_result THEN RAISE EXCEPTION 'Cross-type case identifier was accepted'; END IF;

  -- Audit records reject both UPDATE and DELETE.
  INSERT INTO public.admin_audit_logs (id, actor_profile_id, action, target_type, target_id)
  VALUES (v_audit, v_user, 'schema_test', 'profile', v_user);

  v_blocked := false;
  BEGIN
    UPDATE public.admin_audit_logs SET action='tampered' WHERE id=v_audit;
  EXCEPTION WHEN OTHERS THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Audit-log UPDATE was accepted'; END IF;

  v_blocked := false;
  BEGIN
    DELETE FROM public.admin_audit_logs WHERE id=v_audit;
  EXCEPTION WHEN OTHERS THEN v_blocked := true;
  END;
  IF NOT v_blocked THEN RAISE EXCEPTION 'Audit-log DELETE was accepted'; END IF;

  RAISE NOTICE 'PASS: 11 core tables, forced RLS, closed API grants, location hierarchy, lifecycle metadata consistency, core constraints, timestamp trigger and append-only audit behavior';
END
$$;


-- Public discovery is granted through narrowly scoped RPCs, never base tables.
DO $public_discovery_privileges$
DECLARE
  v_signature text;
  v_function_oid oid;
BEGIN
  FOREACH v_signature IN ARRAY ARRAY[
    'public.cityhaus_public_listings(uuid,text,uuid[],integer,integer)',
    'public.cityhaus_public_listing_detail(uuid)',
    'public.cityhaus_public_locations()',
    'public.cityhaus_public_amenities()'
  ] LOOP
    v_function_oid := to_regprocedure(v_signature);
    IF v_function_oid IS NULL THEN
      RAISE EXCEPTION 'Missing public discovery RPC: %', v_signature;
    END IF;
    IF NOT has_function_privilege('anon', v_function_oid, 'EXECUTE')
       OR NOT has_function_privilege('authenticated', v_function_oid, 'EXECUTE') THEN
      RAISE EXCEPTION 'Anonymous/authenticated execution missing for %', v_signature;
    END IF;
    IF EXISTS (
      SELECT 1
      FROM aclexplode(COALESCE(
        (SELECT proacl FROM pg_proc WHERE oid = v_function_oid),
        acldefault('f', (SELECT proowner FROM pg_proc WHERE oid = v_function_oid))
      )) acl
      WHERE acl.grantee = 0 AND acl.privilege_type = 'EXECUTE'
    ) THEN
      RAISE EXCEPTION 'PUBLIC execute privilege must be revoked for %', v_signature;
    END IF;
  END LOOP;

  IF has_table_privilege('anon', 'public.properties', 'SELECT')
     OR has_table_privilege('anon', 'public.provider_profiles', 'SELECT')
     OR has_table_privilege('anon', 'public.profiles', 'SELECT')
     OR has_table_privilege('anon', 'public.verification_records', 'SELECT')
     OR has_table_privilege('anon', 'public.reservation_requests', 'SELECT') THEN
    RAISE EXCEPTION 'Anonymous base-table read privilege was granted';
  END IF;
END;
$public_discovery_privileges$;
