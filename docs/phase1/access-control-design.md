# CityHaus Phase 1 — Access-Control Design (Pre-implementation)

**Status:** Accepted access-control baseline; local-only implementation in progress  
**Scope:** Local/repository-only design for the approved Phase 1 schema  
**Prerequisite:** I-1 closed schema and lifecycle-integrity CI passed (run #15)  
**Hosted boundary:** No hosted Supabase access, migration, policy, grant, Auth, Storage, secret, or deployment change is authorized.

## 1. Security objectives and invariants

1. Default deny: the existing closed schema remains closed until each capability is explicitly granted through a reviewed policy or trusted server operation.
2. Authentication is identity, not authority. A valid Supabase user is not automatically a provider, moderator, or administrator.
3. Every provider-owned operation is scoped from the authenticated identity to its server-verified provider_profiles row. Never trust a caller-supplied provider/profile/owner ID as proof of ownership.
4. Public browsing exposes only a deliberately allowlisted projection of eligible listings, never unrestricted base-table rows.
5. Guest enquiry submission and token read-back are trusted operations, not direct anonymous table access.
6. Verification evidence and private account, guest, reporter, and reviewer data remain private.
7. Privileged decisions are auditable. Audit records remain append-only and are written in the same trusted transaction as the action where practical.
8. No provider can approve their own property or verification, grant themselves a role, or alter reviewer/audit metadata.
9. A report is not itself a suspension or moderation decision.
10. This document defines access boundaries; it does not silently settle product or operational decisions identified below.

## 2. Principals and capabilities

| Principal | Identity / qualification | Allowed capability envelope | Explicitly not implied |
|---|---|---|---|
| Anonymous visitor | No authenticated identity | Read public listing projection and public catalogue data; initiate guest enquiry/report only through rate-limited trusted operations | No base-table reads/writes, no provider/private data, no role |
| Guest-token holder | Possesses the raw high-entropy token for one enquiry | Read back only that enquiry through a trusted token-verification operation while token is valid and unrevoked | No account, no access to other enquiries, no general guest role |
| Authenticated account holder | Valid Auth identity mapped to profiles.id | Own account/profile operations that are separately approved | No provider/moderator/admin powers merely from login |
| Provider | Authenticated account linked to one provider_profiles row | Own provider profile, properties, property images, own verification submissions and own provider-facing enquiries, subject to field-level restrictions and workflow | No other provider's rows; no approval, suspension override, role assignment, audit mutation or private reviewer notes |
| Moderator | Authenticated account with a separately provisioned moderator capability | View shared queues; atomically claim one eligible unclaimed case; review and decide only cases currently claimed by that moderator; release their own claim through trusted audited operations | No automatic administrator/security/bootstrap capability; no self-review; no guest contact/evidence access by default; no claim stealing or silent reassignment |
| Administrator | Authenticated account with separately provisioned administrator capability | Grant/revoke moderator membership through a narrow audited operation; perform only other explicitly approved administrator operations | No automatic moderator queue/claim or case-review capability; force-release does not permit choosing the next reviewer or deciding the case; no guest contact/evidence access, arbitrary suspension or broad audit access by default |

**Role architecture decision:** Use server-controlled Supabase Auth `app_metadata.cityhaus_roles` with the exact values `moderator` and `administrator`; no roles table is added, preserving the approved 11-table core. Provider status remains relational through `profiles` and `provider_profiles`. Every staff-only Edge Function must fetch the fresh Auth user with `auth.getUser(accessToken)` and read roles only from that returned user's `app_metadata`. Never authorize staff actions from JWT role claims, cached sessions or `user_metadata`. Since already-issued access tokens are stateless and may contain stale claims, no moderator/admin RLS policies may depend on JWT `app_metadata`. Role provisioning, owner-only administrator bootstrap/recovery, revocation behavior and tests are specified in `docs/phase1/authorization-contract.md`.

**Guest distinction:** “Guest” is a per-enquiry token capability, not a global database role or authenticated user category.

## 3. Public listing eligibility and projection

### 3.1 Eligibility predicate

A property may appear publicly only when all conditions are true:

- properties.moderation_status = 'approved';
- properties.publication_status = 'active';
- its provider's profiles.account_status = 'active';
- the provider's authoritative verification outcome is verified, determined from the most recent reviewed terminal verification submission (verified, rejected, expired) ordered by reviewed_at DESC, id DESC; and
- neither the property nor provider is under an administrative hold (represented by the already approved suspended state; no second hold flag).

The authoritative verification rule must be centralized in a trusted query/helper and tested. A pending/action_required submission does not supersede a still-valid prior verified outcome. An expired/rejected latest terminal outcome does.

### 3.2 Public projection

Expose only an explicit allowlist required for public discovery, such as approved property title/description/category, approved administrative location and locality display, capacity, PGK price/pricing basis, approved operational information, eligible property images and provider public display fields. Provider contact channels appear only when the corresponding public field is explicitly populated (the approved opt-in rule).

Never expose through the public projection:
- private profiles fields or account state details;
- business legal name;
- private contact channels not explicitly published;
- moderation/reviewer metadata or internal notes;
- verification records, evidence paths or evidence metadata;
- reservation requests, guest contact/message/token fields;
- reports, reporter identity or report explanation;
- audit records.

Do not expose address_text, precise coordinates or operational instructions until the precise public-field decision is confirmed against the approved product specification. If not explicitly approved for public display, omit them.

**Implementation preference:** a narrowly defined read-only view or trusted read endpoint, with no direct anonymous base-table privileges. The exact mechanism is a later implementation choice after verifying view security semantics, underlying grants and RLS behavior on the pinned Supabase/PostgreSQL versions.

## 4. Table-level access matrix

Legend: **P** = public projection only; **O** = own rows/allowlisted fields; **T** = trusted operation only; **R** = separately authorized review; **A** = administrator-only trusted operation; **—** = no access.

| Table | Anonymous | Guest token | Account holder | Provider | Moderator | Administrator |
|---|---|---|---|---|---|---|
| profiles | — | — | O (own safe fields only) | O (own safe fields only) | R minimum identity fields for a currently claimed case | R minimum target identity only for an explicitly approved administrator operation |
| provider_profiles | P | — | — unless linked as own provider | O (own row; public fields separately allowlisted) | R minimum fields for a currently claimed case | R only when an explicitly approved operation requires it |
| locations | P (active public hierarchy only) | P if needed for enquiry context | P | P | R only as needed for a claimed property case | — pending catalogue-governance approval |
| properties | P | — | — | O (own rows; material edits follow re-review workflow) | R/W only for the moderator's currently claimed moderation case | R only for a separately approved, explicitly assigned case |
| property_images | P (eligible property images only) | — | — | O (own property images) | R only for a currently claimed property case | — unless separately required by an approved case operation |
| amenities | P (active catalogue) | P if needed | P | P (active choices for own property) | R for claimed property context | — pending catalogue-governance approval |
| property_amenities | P (eligible properties only) | — | — | O (own property only; active amenities) | R with a currently claimed property case | — pending catalogue-governance approval |
| reservation_requests | T (submit only) | T (one enquiry read-back only) | — unless also provider | O (own recipient enquiries; approved response fields only) | — no default access | — no default access |
| verification_records | — | — | — | O (own submissions; no internal reviewer notes or evidence content) | R/W only for the moderator's currently claimed case; evidence bytes/paths remain denied | R only for a separately approved, explicitly assigned case; evidence remains separately gated |
| reports | T (submit only) | — | O only if an authenticated reporter view is later approved; default no read | — (no reporter identity/content access) | R/W only for the moderator's currently claimed case; reporter identity excluded | R only for a separately approved, explicitly assigned case; reporter identity excluded |
| admin_audit_logs | — | — | — | — | — | T insert only through trusted audited operations; read pending separate audit-access policy; no update/delete |

This is a capability design matrix, not a promise that a given principal will receive direct SQL table privileges. Where a cell says T, access is through a narrowly scoped trusted operation and not a direct table grant.

## 5. Provider ownership and field boundaries

- Resolve auth.uid() to the corresponding profiles.id, then resolve the provider profile by its unique profile_id. Fail closed if either mapping is missing, ambiguous or inactive.
- For every property/image/amenity/enquiry/verification operation, derive the owning provider from the database relationship. Ignore or cross-check any client-supplied owner identifier.
- Provider reads and updates must include ownership predicates at the data boundary, not only in UI filtering.
- Provider updates must be column-allowlisted. Restricted fields include moderation/publication states except explicitly approved submission/withdrawal transitions, reviewer identity/timestamps, provider account status, provider type, verification outcome, internal notes, token fields, guest-submitted fields and audit fields.
- Material property edits must atomically remove public eligibility and require re-review according to the approved material-field rule. The precise transaction/workflow implementation remains to be designed and tested.
- Provider response to an enquiry may change only the response fields and permitted status transition. Provider cannot change guest content, recipient, property, token hash, token expiry or token revocation.
- Provider verification reads must not reveal internal_reviewer_notes or private evidence bytes outside the approved own-evidence capability.

## 6. Guest enquiry and report operations

### 6.1 Enquiry submission

A trusted operation must:
1. validate the selected property is currently eligible for public enquiry;
2. derive the recipient provider_profile_id from that property server-side;
3. validate required guest contact and request fields using approved limits (do not invent limits);
4. apply abuse controls/rate limits and idempotency safeguards;
5. generate a high-entropy token using a cryptographically secure random source;
6. store only a one-way token verifier/hash and expiry; return the raw token once through the intended response channel;
7. avoid logging raw token, guest contact details or message content; and
8. create the enquiry and its audit/security event atomically where feasible.

### 6.2 Enquiry read-back

A trusted operation must hash/verify the presented token using a constant-time comparison where applicable, locate exactly one enquiry, enforce expiry and revocation on every read, and return only the guest-safe enquiry status/response fields. It must not reveal provider-only metadata, internal notes or other enquiries. Responses should avoid disclosing whether an unknown token corresponds to an existing enquiry.

Token expiry duration, renewal, revocation events and guest response field allowlist remain to be finalized. Do not guess them.

### 6.3 Reports

Anonymous report submission is T only, with abuse controls and exactly one target. Reporter identity/contact must not be provider-visible. A report does not itself change property/provider eligibility. Any resulting action is a distinct moderator/admin decision and must be audited.

## 7. Moderation, administration and audit

- Moderators work from shared queues for properties, verification submissions and reports. Eligible cases are visible with minimal queue metadata; a case must be claimed before full review or decision. Claim uses one conditional database update requiring an eligible state and `assigned_to_profile_id IS NULL`; the first successful claim wins. The case row records `assigned_to_profile_id` and `assigned_at`. Only the current claimant may release the claim. There is no lease expiry; an active administrator may force-release a stalled eligible claim back to the queue with a mandatory reason and audit event, but cannot claim it, choose the next reviewer or decide the case. Claim/release and decisions are trusted operations with fresh Auth checks and audit events.
- A moderator must not review their own provider/property/verification submission or a case where they are the subject; exact conflict-of-interest policy needs approval.
- Moderator authority and administrator authority must be separate. Moderator status must not permit role provisioning, account bootstrap, security configuration or arbitrary account suspension unless expressly approved.
- Administrator role provisioning, revocation and recovery require a documented bootstrap and break-glass process. Never use a hard-coded user ID or client-controlled metadata as the sole authorization mechanism.
- Audit inserts are trusted-only. API roles cannot update/delete audit rows. Audit context must be allowlisted and exclude credentials, raw guest tokens, verification document contents, guest contact details and reporter identity.
- Audit action/target/context allowlists remain a blocker. No implementation should invent a generic unrestricted JSON audit payload.

## 8. Private verification evidence

- Evidence remains in a private bucket; public bucket or permanent public URLs are prohibited for verification documents.
- Storage object path must be generated by trusted code and tied to provider and verification submission. Do not accept arbitrary bucket/path ownership from the client.
- Enforce approved limits: PDF/JPEG/PNG, max five files per submission, 10 MiB each. Verify actual file bytes/content, not only extension or client MIME declaration.
- Provider upload/read capability is limited to their own submission objects. Reviewer access is separately authorized and limited to a case under review.
- No broad bucket listing, cross-provider object reads, public signed URLs or durable shared links.
- Define whether moderators can download originals, whether previews/redaction are required, and how access is logged before implementing evidence access. Storage policies and retention remain separate gates.

## 9. Threat-led negative test matrix

| Threat / attempted bypass | Expected result | Required evidence |
|---|---|---|
| Anonymous direct SELECT on any base table | Denied | SQL/API privilege and RLS tests |
| Anonymous direct INSERT/UPDATE/DELETE on core tables | Denied | SQL/API privilege tests |
| Authenticated user changes client metadata to claim provider/moderator/admin | No privilege change | Auth claim spoofing tests |
| Provider A reads or edits Provider B property/profile/image/verification/enquiry | Denied | Cross-tenant read/write tests |
| Provider submits a forged provider_profile_id | Server derives owner; forged ID ignored/rejected | Trusted operation tests |
| Provider attempts to approve own listing or verification | Denied | Role/transition tests |
| Unverified, suspended or inactive provider listing is queried publicly | Omitted | Public predicate tests |
| Approved listing becomes materially edited | Hidden pending re-review | Atomic transition tests |
| Guest uses expired or revoked enquiry token | Denied | Boundary-time and revocation tests |
| Guest token accesses a different enquiry | Denied | Cross-enquiry token tests |
| Guessing/unknown token reveals record existence | No distinguishable sensitive response | Response-shape/timing review |
| Upload path points to another provider/submission | Denied | Storage ownership tests |
| Public URL retrieves private verification evidence | Denied | Anonymous Storage tests |
| Moderator attempts role provisioning/admin-only action | Denied | Separation-of-duty tests |
| Reviewer attempts self-review/conflicted case | Denied once conflict policy is approved | Conflict-of-interest tests |
| Client inserts or alters audit records | Denied | Privilege and trigger tests |
| API role updates/deletes an audit row | Denied | Append-only tests |
| Audit context includes token/contact/document content | Rejected or redacted by trusted operation | Schema/operation validation tests |

## 10. Decisions required before implementation

The following must be resolved explicitly or kept disabled:
1. Moderator privacy: guest contact details remain denied; decide whether any exceptional disclosure workflow is ever needed. Confirm the proposed conflict-of-interest exclusions.
2. Shared queue operations: the queue/claim model is decided; implementation must prove atomic first-claim-wins, current-claimant-only release and cross-case isolation.
3. Administrator scope: exact additional operations; administrator membership does not grant moderator queue access, guest/report/evidence access or broad audit access.
4. Public projection: resolved for Phase 1 implementation — omit address text, precise coordinates, check-in/check-out instructions and operational contact instructions. Allow only explicitly populated provider public contact channels. Eligible property image metadata/object paths may be listed, while public bucket and Storage policies remain a separate implementation batch.
5. Guest token lifecycle: expiry duration, revocation rules, response fields and rate-limit thresholds.
6. Provider workflow: exact permitted submission/withdrawal transitions and atomic hide/re-review behavior.
7. Evidence review: reviewer download/preview rights, access logging and redaction.
8. Audit allowlists: stable action names, target types and context keys.
9. Retention and deletion: approved PNG legal/privacy schedule; no guessed retention period.
10. Trusted runtime: Edge Function/server runtime, service-role secret custody, deployment and operational monitoring.

## 11. Implementation sequence after design approval

1. Preserve the accepted shared-queue and role-separation decisions; resolve the remaining privacy, conflict, administrator and audit decisions before implementing those capabilities.
2. Build a local role/capability test harness and negative tests before granting access.
3. Implement narrow trusted read/write operations and public projections with explicit field allowlists.
4. Add RLS policies and grants only for the direct row access actually required; keep trusted-only tables closed.
5. Implement private Storage policies and evidence operations after evidence access decisions.
6. Run local disposable Supabase CI with positive and negative authorization tests, including cross-provider isolation and public eligibility.
7. Independently review the diff, tests, privilege inventory and failure behavior.
8. Obtain explicit approval before any hosted migration, Auth/Storage configuration, secret changes, deployment or merge.

**Current decision and implementation status:** Staff roles use fresh Supabase Auth `getUser()` and server-controlled `app_metadata.cityhaus_roles`. Shared review queues, atomic claim/release, administrator force-release, the authenticated local review-queue Edge Function and their local integration tests are implemented on `main`. Public discovery is now implemented as narrowly allowlisted anonymous RPCs for eligible listing search/detail and active location/amenity catalogues. Public eligibility requires an approved and active property, active provider account, active location and latest reviewed terminal verification status of `verified`. Public RPCs do not grant anonymous base-table reads. Local CI is the acceptance gate. No hosted migration, Storage bucket/policy or deployment has been performed.


## 12. Accepted staff-role architecture

The role-storage decision is no longer open: moderator and administrator membership uses server-controlled Supabase Auth `app_metadata.cityhaus_roles`; no additional core table is authorized. Staff-only operations must use a fresh Auth user lookup on every request. JWT claims and cached sessions are not a revocation-safe role source, so staff-role authorization must not be implemented in RLS policies that trust token metadata.

See [Authorization Contract ADR-001](authorization-contract.md) for bootstrap, role lifecycle, service-role boundaries and required integration tests. The pure parser and denial tests are in `supabase/functions/_shared/cityhaus-roles.mjs` and `supabase/tests/security/cityhaus-roles.test.mjs`. These tests do not yet prove Edge Function request authentication, fresh-role lookup or service-role data scoping; those integration tests remain mandatory before staff endpoints are enabled.


## 13. Staff operation inventory

The concrete trusted-operation inventory, moderator/administrator separation, case and field boundaries, candidate state transitions, endpoint acceptance tests and owner-policy blockers are recorded in [Staff Operation Matrix](staff-operation-matrix.md). That matrix is design-only and grants no database, API, Storage or hosted permissions. Where it is more restrictive than this earlier capability sketch, apply the matrix's default-deny rule until the remaining policy decisions are approved.
