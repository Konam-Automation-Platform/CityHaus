# CityHaus I-0 — Environment Compatibility and Exact Schema Definition Review

**Status:** I-0 environment validation PASS; I-1 closed core schema and lifecycle-integrity regression suite implemented and locally verified  
**Baseline:** Owner-approved Batches 1–13 and Batch 14 implementation-readiness plan  
**Parent:** `phase1/supabase-db-foundation`  
**Scope:** Environment evidence and exact schema-definition review only  
**Hosted boundary:** No hosted SQL, migrations, Auth, Storage, secrets, deployment or project configuration

## 1. Purpose and result

This record documents the completed I-0 environment validation and the I-1 closed-schema implementation. Unresolved product, security and data-governance decisions remain explicitly outside this batch.

The approved inventory remains exactly 11 core tables:

1. `profiles`
2. `provider_profiles`
3. `locations`
4. `properties`
5. `property_images`
6. `amenities`
7. `property_amenities`
8. `reservation_requests`
9. `verification_records`
10. `reports`
11. `admin_audit_logs`

Supporting views, indexes, constraints, triggers, functions and Storage objects do not expand this inventory.

**I-0 result: PASS. I-1 local schema validation: PASS.** GitHub Actions run #11 validated the original closed schema against commit `805da4fe29009c1ee153f68a6b9c57e7aa494319`. Follow-on lifecycle-integrity regression tests were added in commit `b22d669fc6e7f7677dcb45c60159d13d8a94cda9` and **run #15 passed** against that exact commit on 2026-12-13. Run #15 installed and version-checked Supabase CLI 3.5.0, started a disposable local Supabase stack, reset only the local database from repository migrations, asserted PostgreSQL 17, executed the expanded CityHaus schema assertions, captured stack status and stopped the stack. Every job step completed successfully; the database major-version assertion and schema tests passed. This is local CI evidence, not a hosted database test. No workflow or code was added to `main`.

## 2. Environment compatibility register

| Component | Required/target | Evidence available | Result |
|---|---|---|---|
| PostgreSQL major | 17 | GitHub Actions run #11 asserted PostgreSQL 17.12 in the disposable local stack. | PASS |
| Supabase CLI | Pinned, reproducible version | Supabase CLI 3.5.0 installed and version-checked in run #11. | PASS |
| Docker Engine | Supported local container runtime | GitHub-hosted runner successfully started the disposable Supabase containers in run #11. | PASS on CI runner; not a claim about Android local runtime |
| Supabase local stack | Disposable local instance | Stack startup, clean `supabase db reset`, status capture and shutdown all passed in run #11. | PASS |
| Migration engine | Clean apply and deterministic reset | Initial core migration applied successfully during clean local reset in run #11. | PASS |
| Database tests | CityHaus-specific structural assertions | `supabase/tests/schema/core_schema_assertions.sql` passed in run #11, including location hierarchy and core integrity checks. Authorization tests remain a later gate. | PASS for structural schema assertions |
| Storage tests | Local Supabase Storage | No buckets or policies implemented. | NOT RUN |

### 2.1 Required local-only validation environment

Because the owner works Android-first, validation is performed on a GitHub-hosted ephemeral runner. The implemented workflow has now completed successfully in run #11.

The runner must:
- use an ephemeral GitHub-hosted Linux runner;
- install a pinned Supabase CLI version and use the repository's committed local config;
- start only the local Supabase stack and its disposable containers;
- verify the actual local database reports PostgreSQL 17;
- run clean reset, migration checks and CityHaus tests;
- use no hosted Supabase project reference, access token, service-role key, database password or production secret;
- have no Render deploy hook or deployment job;
- run for pull requests only, with least-privilege workflow permissions;
- publish concise test summaries and retain diagnostic logs as workflow artifacts where safe.

The current workflow is limited to disposable local database validation; it contains no hosted project link, production credentials or deployment job. Keep this separation intact in future edits.

A GitHub runner can validate the committed code in an ephemeral environment; it does not establish that the owner's phone can run Docker locally. The result must be described accurately.

### 2.2 Local configuration review

Existing `supabase/config.toml` is local-development configuration and contains:
- `project_id = "cityhaus"`;
- `[db].major_version = 17`;
- local API, database and Studio ports;
- migrations enabled with no schema paths;
- an empty seed file;
- Storage enabled with a 50 MiB global local limit;
- local Auth URL/redirect defaults and email confirmations disabled.

The 50 MiB local Storage global limit is not the product-level file policy. The approved per-object rules remain 5 MiB for public property images and 10 MiB for private verification evidence; trusted upload validation and bucket-specific limits must enforce these independently. The local Auth settings are not production approval and must not be copied to the hosted project.

Do not run `supabase link`, `supabase db push`, `supabase migration up`, or any remote-targeting command as part of I-0.

## 3. Cross-cutting SQL conventions

The following are the approved technical baseline:
- UUID primary keys; `gen_random_uuid()` for generated IDs, except Auth-derived `profiles.id`.
- `timestamptz NOT NULL DEFAULT now()` for UTC timestamps.
- Trusted `BEFORE UPDATE` timestamp triggers on mutable tables.
- `text` status columns with named CHECK constraints; no PostgreSQL enum dependency.
- Phase 1 currency fixed to `PGK`; monetary amounts use `numeric(12,2)`, never floating point.
- Requested check-in/check-out use `date`.
- Optional coordinates use nullable `numeric(9,6)` latitude/longitude, range-checked and paired; no PostGIS.
- Explicit foreign keys; `ON DELETE RESTRICT ON UPDATE RESTRICT` by default.
- Row-local rules use CHECK constraints; cross-row ownership/hierarchy invariants use reviewed composite FKs or narrow trusted triggers.
- Every field must have a documented type, nullability, default, constraint, ownership, mutability, privacy classification, FK action and index justification before SQL is written.
- Do not invent text-length, capacity, retention, location-code or rate-limit values.

## 4. Table definition matrix

The following is the proposed implementation matrix reconciled from Batch 12 technical recommendations and Batch 13 owner-approved product decisions. It is a review specification, not SQL.

### 4.1 `profiles`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; no default | PK; FK to `auth.users(id)`; RESTRICT delete/update; Auth identity |
| `account_status` | text | NOT NULL; `active` | CHECK: `active`, `suspended`, `closure_pending`, `closed`; restricted lifecycle field |
| `display_name` | text | NOT NULL | Private account profile; public provider display name is separate |
| `contact_email` | text | NULL | Private; do not duplicate Auth credential without need |
| `contact_phone` | text | NULL | Private |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |
| `closed_at` | timestamptz | NULL | Closure timestamp; CHECK closed state consistency |

Provider cannot set restricted account states or reopen a closed account. No public base-table access.

### 4.2 `provider_profiles`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `profile_id` | uuid | NOT NULL | UNIQUE FK to `profiles(id)`; RESTRICT |
| `provider_type` | text | NOT NULL | CHECK `individual` / `business`; immutable via ordinary profile update |
| `public_display_name` | text | NOT NULL | Public allowlisted |
| `public_description` | text | NULL | Public allowlisted |
| `business_legal_name` | text | NULL | Private business identity only; never public |
| `public_email` | text | NULL | Public only when explicitly opted in |
| `public_phone` | text | NULL | Public only when explicitly opted in |
| `public_whatsapp` | text | NULL | Public only when explicitly opted in |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

Public projection is limited to public display name, provider type label, public description and independently opted-in contact channels. For each channel, a provider explicitly populating its corresponding public field is the opt-in action; NULL means not published/opted out. Clearing the field revokes publication. The application must not copy private profile contacts into these fields automatically. Private account contacts, legal identity, verification internals and reviewer notes are excluded.

### 4.3 `locations`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `name` | text | NOT NULL | Official/admin-curated name |
| `location_type` | text | NOT NULL | CHECK `province`, `district`, `llg`, `ward` |
| `parent_location_id` | uuid | NULL | Self-FK RESTRICT; only Province root has no parent |
| `country_code` | char(2) | NOT NULL; `PG` | CHECK fixed to `PG` |
| `is_active` | boolean | NOT NULL; `true` | Admin-controlled |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

Hierarchy transitions must be validated (Province → District → LLG → Ward) by a narrow trusted trigger/import path. No provider can create or edit administrative directory rows. Do not invent official codes or normalized-name uniqueness before the NSO source and duplicate-name behavior are verified.

### 4.4 `properties`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `provider_profile_id` | uuid | NOT NULL | FK to `provider_profiles(id)`; RESTRICT |
| `location_id` | uuid | NOT NULL | FK to `locations(id)`; RESTRICT |
| `locality_label` | text | NULL | Separate from administrative hierarchy |
| `address_text` | text | NULL | Listing location detail; no personal address in public projection |
| `title` | text | NOT NULL | Material field |
| `description` | text | NOT NULL | Material field |
| `property_type` | text | NOT NULL | CHECK ten approved categories |
| `latitude` | numeric(9,6) | NULL | Range -90 to 90; paired with longitude |
| `longitude` | numeric(9,6) | NULL | Range -180 to 180; paired with latitude |
| `price_amount` | numeric(12,2) | NULL | Positive when not quote-on-request |
| `currency_code` | char(3) | NOT NULL; `PGK` | CHECK fixed to PGK |
| `pricing_basis` | text | NOT NULL | CHECK six approved bases |
| `capacity` | integer | NOT NULL | Positive; no unapproved category-specific range |
| `moderation_status` | text | NOT NULL; `draft` | CHECK `draft`, `submitted`, `approved`, `rejected`, `suspended`; admin-controlled except provider submission/withdrawal transitions |
| `publication_status` | text | NOT NULL; `inactive` | CHECK `active`, `inactive`; provider-controlled only through approved workflow |
| `availability_notes` | text | NULL | Approved non-material operational field |
| `check_in_instructions` | text | NULL | Approved non-material operational field |
| `check_out_instructions` | text | NULL | Approved non-material operational field |
| `operational_contact_instructions` | text | NULL | Approved non-material operational field |
| `submitted_at` | timestamptz | NULL | Workflow timestamp |
| `reviewed_at` | timestamptz | NULL | Trusted reviewer timestamp |
| `reviewed_by` | uuid | NULL | FK to `profiles(id)`; RESTRICT |
| `provider_visible_review_reason` | text | NULL | Provider feedback; distinct from private reviewer notes |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

The five-condition public predicate is mandatory: moderation approved; publication active; provider account active; authoritative provider verification outcome verified; no administrative hold. It is derived, never a client-writable flag.

The non-material allowlist is exactly the approved operational groups above. All unlisted fields, including title, description, category, location/locality, pricing/basis, capacity, amenities and all images, are material and trigger atomic hide/re-review.

**Hold representation:** Use the already approved trusted lifecycle states: property moderation `suspended` and provider account `suspended`. These are administrator-controlled and remove public eligibility. Do not add a second client-writable hold flag. Any separate hold mechanism would require a documented need and review.

### 4.5 `property_images`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `property_id` | uuid | NOT NULL | FK to `properties(id)`; RESTRICT |
| `storage_path` | text | NOT NULL | UNIQUE; trusted path convention `<provider_uuid>/<property_uuid>/<image_uuid>.<ext>` |
| `alt_text` | text | NOT NULL | Non-sensitive image description |
| `display_order` | integer | NOT NULL; `0` | CHECK >= 0 |
| `is_primary` | boolean | NOT NULL; `false` | Partial unique index: at most one primary per property |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |

Limits: JPEG/PNG/WebP, 5 MiB each, max 10 per property. Actual bytes/content and aggregate count are checked at trusted upload boundary. Public bucket direct-URL exposure caveat remains mandatory; no image uploads before the explicit exposure decision.

### 4.6 `amenities`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `name` | text | NOT NULL | Admin catalogue |
| `slug` | text | NOT NULL | UNIQUE stable lowercase identifier |
| `description` | text | NULL | Catalogue description |
| `is_active` | boolean | NOT NULL; `true` | Admin-controlled |
| `display_order` | integer | NOT NULL; `0` | CHECK >= 0 |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

No seed rows until a small PNG accommodation amenity catalogue is reviewed and approved.

### 4.7 `property_amenities`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `property_id` | uuid | NOT NULL | FK to `properties(id)`; RESTRICT |
| `amenity_id` | uuid | NOT NULL | FK to `amenities(id)`; RESTRICT |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |

Composite PK `(property_id, amenity_id)`. Provider can select only active amenities for own property. Public read follows the five-condition property eligibility predicate.

### 4.8 `reservation_requests`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `property_id` | uuid | NOT NULL | Part of composite FK to `properties(id, provider_profile_id)` |
| `provider_profile_id` | uuid | NOT NULL | Recipient derived server-side; same composite FK |
| `guest_name` | text | NOT NULL | Private guest data |
| `guest_email` | text | NULL | Private; at least one contact field required |
| `guest_phone` | text | NULL | Private; at least one contact field required |
| `check_in` | date | NOT NULL | Requested date only |
| `check_out` | date | NOT NULL | CHECK > check_in |
| `guest_count` | integer | NOT NULL | CHECK > 0; category-specific upper bounds not invented |
| `message` | text | NOT NULL | Private guest message |
| `status` | text | NOT NULL; `new` | CHECK `new`, `viewed`, `responded`, `closed`, `spam`; spam reserved for trusted abuse/admin operation |
| `provider_response` | text | NULL | One current response only |
| `response_by_profile_id` | uuid | NULL | FK to `profiles(id)`; must match owning provider identity |
| `responded_at` | timestamptz | NULL | Last response timestamp |
| `guest_token_hash` | bytea | NOT NULL | Unique verifier/hash; never raw token |
| `guest_token_expires_at` | timestamptz | NOT NULL | Enforced on every read-back |
| `guest_token_revoked_at` | timestamptz | NULL | Revocation |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

Use a composite FK tying `(property_id, provider_profile_id)` to the unique pair on properties. Provider cannot alter guest-submitted content, property, recipient or token fields. Anonymous submit/read-back uses trusted server-side functions; no direct anon core-table writes. Raw token returned once, never logged. One current provider response; no response-history table.

### 4.9 `verification_records`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `provider_profile_id` | uuid | NOT NULL | FK to `provider_profiles(id)`; RESTRICT |
| `verification_type` | text | NOT NULL | CHECK `individual` / `business`; must match provider type at submission |
| `status` | text | NOT NULL; `pending` | CHECK `pending`, `action_required`, `verified`, `rejected`, `expired` |
| `submitted_at` | timestamptz | NOT NULL; `now()` | Submission timestamp |
| `reviewed_at` | timestamptz | NULL | Trusted reviewer timestamp |
| `reviewed_by` | uuid | NULL | FK to `profiles(id)`; RESTRICT |
| `provider_feedback` | text | NULL | Provider-visible only |
| `internal_reviewer_notes` | text | NULL | Admin-private |
| `evidence_objects` | jsonb | NOT NULL | Bounded array up to five non-sensitive object references/metadata; no document bytes or extracted contents |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

Each submission is a separate row. Partial unique index permits at most one active `pending`/`action_required` submission per provider. Private bucket only; PDF/JPEG/PNG, 10 MiB each, max five per submission. A pending resubmission does not silently revoke a still-valid verified outcome.

**Authoritative outcome rule:** determine the current outcome from the most recent *reviewed terminal submission* for that provider (status in `verified`, `rejected`, `expired`), ordered by `reviewed_at DESC, id DESC`. Pending/action-required submissions do not supersede a still-valid prior verified outcome. `reviewed_at` is the effective timestamp of the decision. Expiry is an explicit trusted transition to `expired`; no automatic time-based expiry period is introduced until a renewal period is approved. The query/helper implementing this rule must be centralized and tested. This avoids adding an unapproved verification table or guessed expiry column.

### 4.10 `reports`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `property_id` | uuid | NULL | FK to `properties(id)`; RESTRICT |
| `provider_profile_id` | uuid | NULL | FK to `provider_profiles(id)`; RESTRICT |
| `reporter_profile_id` | uuid | NULL | FK to `profiles(id)`; NULL permits anonymous report |
| `reason_code` | text | NOT NULL | CHECK seven approved reason codes |
| `explanation` | text | NULL | Private |
| `status` | text | NOT NULL; `new` | CHECK `new`, `under_review`, `action_required`, `resolved`, `dismissed` |
| `reviewed_by` | uuid | NULL | FK to `profiles(id)`; RESTRICT |
| `reviewed_at` | timestamptz | NULL | Trusted reviewer timestamp |
| `internal_reviewer_notes` | text | NULL | Admin-private |
| `created_at` | timestamptz | NOT NULL; `now()` | UTC |
| `updated_at` | timestamptz | NOT NULL; `now()` | Trusted trigger |

CHECK exactly one of `property_id` or `provider_profile_id` is populated. A report alone does not suspend a target. Reporter identity/contact and report content are not provider-visible.

### 4.11 `admin_audit_logs`

| Column | Type | Null/default | Rules and classification |
|---|---|---|---|
| `id` | uuid | NOT NULL; `gen_random_uuid()` | PK |
| `actor_profile_id` | uuid | NOT NULL | FK to `profiles(id)`; RESTRICT |
| `action` | text | NOT NULL | Stable namespaced action identifier |
| `target_type` | text | NOT NULL | Approved target category; exact allowlist required |
| `target_id` | uuid | NOT NULL | Typed target descriptor; polymorphic |
| `context` | jsonb | NOT NULL; empty object | Strict non-sensitive allowlist; no secrets, tokens, document contents, guest contact or reporter identity |
| `occurred_at` | timestamptz | NOT NULL; `now()` | UTC |

Append-only; no API-role UPDATE/DELETE. Inserts only through trusted admin operation. Ordinary admin read is restricted to authorized administrators; mutation denied.

## 5. Candidate index and constraint inventory

- PKs on all tables; unique `provider_profiles(profile_id)`; unique `amenities(slug)`; unique `property_images(storage_path)`; composite PK `property_amenities(property_id, amenity_id)`.
- Unique `properties(id, provider_profile_id)` to support the composite enquiry recipient FK.
- Partial unique `property_images(property_id) WHERE is_primary`.
- Partial unique `verification_records(provider_profile_id)` for status in (`pending`, `action_required`).
- Unique index on `reservation_requests(guest_token_hash)`.
- CHECK constraints for controlled values, paired/ranged coordinates, PGK-only currency, pricing basis/amount consistency, positive capacity/guest count, check-out after check-in, exactly one report target, and nonnegative display order.
- Candidate access-path indexes from Batch 12: locations parent/type/active; properties provider/status, location/status and type/status; images property/order; enquiries provider/status/created and property/created; verification provider/submitted; reports status/created and target/status; audit actor/time and target/time.
- Do not add full-text, GIN, geospatial or speculative indexes without query-plan evidence.

## 6. Exact-definition blockers and safe dispositions

These items are not silently filled by this package:

1. **Text and payload limits:** exact maximum lengths for user text, image alt text, guest message, provider response, report explanation and reviewer notes. These must be consistent between DB constraints and trusted endpoint validation. Keep PostgreSQL fields as `text`; do not invent numeric limits.
2. **Location source and uniqueness:** validate NSO dataset currency, coverage, identifiers and reuse terms before adding official codes or uniqueness assumptions.
3. **Amenity seed data:** approve a small PNG accommodation catalogue before seed rows are added.
4. **Admin audit allowlists:** finalize stable target types, action identifiers and safe context keys.
5. **Storage public exposure:** explicitly retain public-object behavior with its known direct-URL limitation, or approve a private/signed/proxy alternative. The alternative changes the approved public-bucket direction.
6. **Runtime boundary:** exact trusted Edge Function/runtime deployment and secret-management approach remains a separate operational design gate.
7. **Retention:** no retention values or automated deletion jobs until qualified PNG legal/privacy review and an approved schedule.

These are focused blockers. They do not authorize a twelfth table or reopen settled product decisions.

## 7. I-0 acceptance and I-1 result

I-0 acceptance criteria are satisfied by run #11: the workflow is isolated to a disposable local stack, pins Supabase CLI 3.5.0, confirms PostgreSQL 17.12, cleanly applies the migration, runs the structural assertions and shuts down the stack.

I-1 has implemented the exact 11-table closed core schema with foreign keys, checks, indexes, timestamp triggers, append-only audit-log protection and the Province → District → LLG → Ward hierarchy trigger. RLS is enabled and forced on all 11 tables; `anon` and `authenticated` table privileges are revoked and no client policies are present. The complete local schema assertion script passed in CI #11.

The cross-table and lifecycle integrity review is complete for the constraints currently encoded in the schema. The regression suite now explicitly rejects incomplete property, verification and report review metadata, and incomplete reservation response metadata. Run #15 passed these tests. This validates database consistency only; it does not define who may perform the corresponding transitions. The next engineering gate is a separate, local-only access-control design: role and capability matrix, public-read eligibility, provider ownership, guest-token operations, moderator/admin authority, private evidence access, audit boundaries, deny-by-default grants and a threat-led test plan. No policies or trusted endpoints are implemented by that design stage.

## 8. Authorization boundary

The owner has authorized local-only implementation preparation. This branch is limited to repository documentation and reviewable local engineering work. It does not authorize:
- linking to or modifying hosted Supabase;
- applying any migration to hosted CityHaus;
- creating hosted tables, policies, buckets or functions;
- changing hosted Auth, MFA, SMTP or secrets;
- deployment, public release, paid services or destructive actions;
- merging PR #2, this branch or any other preparation branch.

Any future hosted operation and production deployment require separate explicit approval. A passing CI run does not imply merge or deployment approval.


## 9. Lifecycle integrity regression evidence

The migration enforces paired reviewer identity and review timestamp for properties, verification records and reports. Reservation response text, responding profile and response timestamp must be present together; the `responded` status also requires the response metadata. These constraints were already present in the migration; the follow-on change added behavioural regression cases rather than duplicating the constraints.

The expanded assertion script verifies that:
- a property review timestamp without a reviewer is rejected;
- a verification review timestamp without a reviewer is rejected;
- a report review timestamp without a reviewer is rejected; and
- a reservation response without its responding profile and timestamp is rejected.

**GitHub Actions run #15: PASS** — [run details](https://github.com/Konam-Automation-Platform/CityHaus/actions/runs/48948071546), commit `b22d669fc6e7f7677dcb45c60159d13d8a94cda9`. The disposable stack started, the clean local reset succeeded, PostgreSQL 17 was confirmed, all schema assertions passed, status was captured and the stack was stopped. This is not hosted Supabase validation.

## 10. Next gate — access-control design (not implementation)

The access-control design must translate the existing product and privacy boundaries into explicit, testable authorization rules before any RLS policy, grant, RPC or Edge Function is implemented.

Design deliverables:
1. A role/capability matrix separating anonymous visitors, authenticated guests, providers, moderators and administrators. Authentication alone must never imply moderation or administrator authority.
2. A data-access matrix for each of the 11 tables and any narrowly defined public projection. Public browsing must expose only approved-and-active properties whose provider account is active, whose authoritative verification outcome is verified, and which are not under an administrative hold.
3. Provider ownership rules: a provider may access only their own provider profile, properties, images, verification submissions and provider-facing enquiries; provider-supplied identifiers must not be trusted to establish ownership.
4. Guest enquiry operations: public submission only through a trusted operation; recipient/provider identity derived from the selected property; guest read-back only through a high-entropy raw token returned once and stored only as a hash; enforce expiry and revocation on every read.
5. Moderation and administration: separate moderator review capability from administrator account/security capabilities; all decisions and privileged changes must be audited; no self-approval or provider elevation path.
6. Verification evidence: private storage only, with narrowly authorized provider upload/read and reviewer access; no public object URLs or broad bucket listing.
7. Audit log rules: trusted inserts, append-only behavior, no provider/guest access, and narrowly scoped administrator reads; action, target and context allowlists remain a blocker until finalized.
8. A threat-led negative test matrix covering cross-provider reads/writes, role spoofing, direct table access, hidden/unverified listings, expired/revoked guest tokens, evidence path traversal, moderator/admin separation and audit tampering.

Open decisions must be labelled rather than guessed. In particular, do not infer role assignment/bootstrap, whether moderators may read all guest contact details, retention periods, evidence download rules, or public contact visibility beyond the already approved explicit opt-in fields. Keep implementation closed by default until each decision is resolved.

## 11. Staff authorization architecture decision

The staff role model is now decided: use server-controlled Supabase Auth `app_metadata.cityhaus_roles` for `moderator` and `administrator`, with provider identity continuing to come from the existing relational profile/provider mapping. No roles table is added; the approved core schema remains exactly 11 public tables.

Sensitive staff operations must fetch the current Auth user with `auth.getUser(accessToken)` for each request and inspect only the fresh user's `app_metadata`. Do not authorize from JWT claims, cached sessions or `user_metadata`; already-issued JWTs can retain stale role claims after revocation. Therefore staff roles must not be checked in RLS policies using token metadata. The accepted lifecycle and security contract is documented in [authorization-contract.md](authorization-contract.md).

A pure fail-closed role parser and denial tests have been added. The local CI workflow now runs those Node tests and the SQL schema assertion additionally enforces that the public schema contains exactly the approved 11 base tables. Edge Function integration tests, RLS policy tests and service-role scoping tests remain future local-only gates.
