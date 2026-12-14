# CityHaus Phase 1 — Staff Operation Matrix

**Status:** Design-only authorization inventory; not an implementation grant  
**Scope:** Approved Phase 1 schema and staff-role contract (ADR-001)  
**Branch:** `implementation/i0-environment-schema-definition`  
**Hosted boundary:** This document authorizes no hosted Supabase change, migration, Auth role assignment, RLS policy, grant, Storage policy, secret, deployment or merge.

## 1. Purpose and governing rules

This matrix converts the access-control design into a concrete operation inventory for future trusted endpoints. It is intentionally narrower than table-level access: a staff role grants only the named operation, target scope and fields below.

The following rules apply to every staff operation:

1. Require a valid authenticated request and perform a fresh Supabase Auth `getUser(accessToken)` lookup for every privileged request.
2. Read staff roles only from the fresh user's server-controlled `app_metadata.cityhaus_roles`; never use `user_metadata`, cached sessions or JWT role claims as the authorization source.
3. Resolve the actor's `profiles.id` from the fresh Auth user ID and require an active profile. Never accept a caller-supplied actor ID.
4. Enforce the requested role, target state, case scope and field allowlist inside the trusted operation—not in the UI.
5. Reject self-review and conflicted cases. The exact conflict rule remains subject to owner policy; until then, deny any case where the actor is the provider, reporter or otherwise the subject of the decision.
6. Perform the state change and its audit insert atomically where practical. If audit insertion fails, the privileged state change must fail.
7. Do not expose unrestricted base-table access or a generic service-role data proxy. Service-role access, where unavoidable, must be narrowly filtered and selected.
8. Fail closed on missing roles, inactive profiles, lookup failures, unknown actions, invalid transitions, missing audit metadata or unresolved privacy permissions.

The role model remains the one approved in [Authorization Contract ADR-001](authorization-contract.md): exact staff roles are `moderator` and `administrator`; no roles table is added. Provider authority remains relational.

## 2. Operation inventory

| Operation ID | Purpose and target | Moderator | Administrator | Required scope / fields |
|---|---|---:|---:|---|
| ST-QUEUE-01 | View shared review queues | Allow | Deny unless a separate review capability is approved | Eligible case summary, status, submission/creation time and claimed/unclaimed indicator only; no guest contact or verification evidence. Claimed cases remain visible as claimed but are not claimable by another moderator. |
| ST-QUEUE-02 | Claim or release a review case | Allow | Deny | Atomic first-claim-wins update on an eligible unclaimed case; actor derived from fresh Auth identity; persist `assigned_to_profile_id` and `assigned_at`; only current claimant may release. Claim/release events must be audited. |
| ST-QUEUE-03 | Force-release a stalled claim back to the shared queue | Deny | Allow with mandatory reason and audit | Active administrator may clear assignment metadata only for an eligible case; cannot claim it, choose a replacement reviewer or decide the case. This narrow recovery action is audited with a reason. |
| ST-VER-01 | Read a verification submission for review | Allow only for the current claimant | Deny unless a separate review capability is approved | One authorized case; submission status, submitted time, provider type and minimum provider identity needed to assess it. No unrestricted provider profile. |
| ST-VER-02 | Decide verification: verify, reject or request correction (`action_required`) | Allow only for the current claimant | Deny unless a separate review capability is approved | One authorized case; status, provider-facing feedback, reviewer actor and review time. Internal notes are separate and not provider-visible. |
| ST-VER-03 | Read/download verification evidence objects | **Deny pending policy** | **Deny pending policy** | No evidence bytes, object paths or signed URLs until reviewer access, download/preview, redaction and access logging are explicitly approved. |
| ST-PROP-01 | Read a submitted property moderation case | Allow only for the current claimant | Deny unless a separate review capability is approved | One submitted case; listing content and fields needed for moderation. Do not expose guest enquiries, unrelated provider records or private account data. |
| ST-PROP-02 | Approve or reject a submitted property | Allow only for the current claimant | Deny unless a separate review capability is approved | Only valid submitted-state transitions; set reviewer identity/time from trusted actor. Rejection reason must use the approved provider-visible field, `provider_visible_review_reason`. The current properties schema has no internal moderation-notes column; do not invent one in this operation. |
| ST-PROP-03 | Suspend/reactivate a property or provider | **Deny** | **Deny pending explicit policy** | No staff suspension or reactivation capability is granted by this matrix. Existing approved states do not by themselves authorize who may change them. |
| ST-REP-01 | Read and triage a report | Allow only for the current claimant | Deny unless a separate review capability is approved | One report case; reason, explanation, target and status. Reporter identity/contact is excluded by default. |
| ST-REP-02 | Set report status: under review, action required, resolved or dismissed | Allow only for the current claimant | Deny unless a separate review capability is approved | Valid report-state transitions only; reviewer identity/time and internal reviewer note. Report resolution does not itself suspend a property/provider. |
| ST-ENQ-01 | Read guest enquiry contact details or message | **Deny** | **Deny** | Staff roles receive no general reservation-request access. No guest name, email, phone, message or token data. |
| ST-AUD-01 | Read audit history for a specific staff decision/case | **Deny** | **Deny pending audit-access policy** | No audit read endpoint until scope, purpose, retention and export restrictions are approved. |
| ST-ROLE-01 | Grant/revoke moderator role | Deny | Allow | Active administrator only; target identity resolved server-side; preserve unrelated app_metadata; audit before/after role membership without secrets. |
| ST-ROLE-02 | Grant/revoke administrator role or bootstrap/recover first administrator | Deny | Deny in-app | First administrator bootstrap and administrator recovery remain owner-controlled out-of-band. No application endpoint may promote an administrator. |
| ST-CAT-01 | Maintain approved catalogue data (amenities and locations) | Deny | **Not yet granted** | Requires separate data-governance approval, validation/source rules and audit design. Do not assume administrator role alone grants catalogue mutation. |
| ST-SEC-01 | Change Auth, security, Storage, retention or system configuration | Deny | Deny in application | Owner/operator-controlled change process only; separate approval and operational controls required. |

**Interpretation:** “Allow” means the role may invoke only the narrow trusted operation described, after all checks pass. It does not grant direct table privileges. “Deny pending policy” means the endpoint must not be implemented or exposed until the named policy is decided and documented.

## 3. Case and field boundaries

### 3.1 Verification

- A moderator sees eligible cases in a shared queue. Claiming is required before opening the full case or taking a decision. A reviewer may see only the claimed submission and minimum provider information necessary to assess it.
- `verification_records.status`, `provider_feedback`, `reviewed_at` and `reviewed_by` are controlled by the trusted decision operation.
- `internal_reviewer_notes` are staff-only and must never appear in provider responses.
- `evidence_objects` contains private object metadata; it is not permission to retrieve object bytes or paths.
- A new `pending` or `action_required` submission must respect the existing one-active-submission invariant.
- Verification decisions must not allow a provider or conflicted reviewer to approve their own submission.

### 3.2 Property moderation

- Reviewers receive one submitted property case only after claiming it, not unrestricted access to the provider's account.
- A decision updates only the allowed moderation fields and reviewer metadata.
- Approval alone does not bypass the public eligibility predicate: provider account status and latest authoritative verification outcome must also qualify.
- A report is not an automatic moderation decision.
- Property/provider suspension and reactivation are deliberately excluded pending a separately approved policy and due-process workflow.

### 3.3 Reports

- A report reviewer may see the report reason, explanation and target needed to assess the case only after claiming it.
- `reporter_profile_id` and any reporter contact information are not returned by default.
- The target may be a property or provider, but the existing exactly-one-target invariant must remain enforced.
- Closing or dismissing a report does not itself change the target property's moderation/publication state or provider account status.

### 3.4 Guest enquiries

- Moderators and administrators have no default access to `reservation_requests`.
- Provider access remains limited to enquiries addressed to that provider, with provider response fields allowlisted.
- Guest token hash, raw token, expiry and revocation data are never returned to staff.
- A future exceptional disclosure workflow would require a named purpose, narrow case scope, field-level approval, audit and privacy review; no such workflow is currently authorized.

### 3.5 Audit records

- The trusted operation derives `actor_profile_id` from the fresh Auth identity.
- Audit rows are append-only. No staff operation may update or delete an existing audit record.
- The initial event envelope should contain only: stable action code, target type, target ID, actor profile ID, occurrence time, and a small allowlisted context object.
- Context must not contain passwords, access/refresh tokens, raw guest tokens, guest contact details, report reporter identity, evidence bytes, private storage paths or unrestricted request bodies.
- The exact action, target-type and context-key allowlists must be frozen before audit-writing endpoints are implemented.
- No administrator audit-read endpoint is authorized until a separate audit-access policy defines scope, purpose, retention and export restrictions.

## 4. Required state-transition controls

| Domain | Permitted staff transition candidates | Mandatory checks |
|---|---|---|
| Verification | `pending → verified`, `pending → rejected`, `pending → action_required`, `action_required → verified`, `action_required → rejected` | Fresh role check; active actor profile; no conflict; current state matches expected state; provider feedback requirements; reviewer/time pair set by server; audit succeeds. |
| Property moderation | `submitted → approved`, `submitted → rejected` | Fresh role check; active actor profile; no conflict; current state matches expected state; public eligibility is recomputed independently; audit succeeds. |
| Report triage | `new → under_review`, `under_review → action_required`, `under_review → resolved`, `under_review → dismissed`, `action_required → under_review`, `action_required → resolved`, `action_required → dismissed` | Fresh role check; active actor profile; target still exists; exactly-one-target invariant; reporter privacy; no automatic target suspension; audit succeeds. |

These are proposed endpoint transition allowlists, not permission to alter the database now. Before implementation, reconcile every transition against the approved product workflow and existing schema constraints. Any transition not listed must be rejected.

## 5. Separation of duties

- Moderator does not grant/revoke roles, bootstrap administrators, change security configuration or access broad audit history.
- Administrator role does not automatically include guest-contact disclosure, evidence download, arbitrary account suspension or unrestricted personal-data access.
- A staff member must not review their own provider, property, verification submission or report where they are the reporter/subject.
- The first administrator is provisioned out-of-band by the verified project owner. Application code must never create or promote the first administrator.
- Moderator grants/revocations are performed only by an active administrator through a narrow operation and audited. Moderators use a shared queue per review family. A case is claimable only while eligible and unclaimed; the database performs a conditional update so the first successful claim wins. The current claimant may release a claim; another moderator may then claim it. There is no automatic lease expiry. To recover a stalled claim, an active administrator may force-release it back to the queue with a mandatory reason and audit event; the administrator cannot claim the case, choose its next reviewer or decide it merely by holding the administrator role. A claim remains attached to the case through the decision for accountability; terminal cases leave the eligible queue.
- Administrator role revocation and recovery remain owner-controlled; an in-app administrator must not be able to promote another administrator.

## 6. Minimum endpoint acceptance tests

Each implemented operation must include positive and negative tests against a disposable local Supabase stack. At minimum:

1. Anonymous request is rejected.
2. Authenticated account without the required role is rejected.
3. A moderator cannot call an administrator-only operation.
4. An administrator is not implicitly treated as a moderator unless the operation explicitly accepts the administrator role.
5. A role inserted into `user_metadata` does not grant access.
6. Revoking a role is effective on the next request even when the caller reuses an older access token, because the endpoint performs fresh `getUser()`.
7. Missing, inactive or suspended actor profile is denied.
8. Caller-supplied actor/profile/provider IDs cannot change the derived actor or broaden case scope.
9. Cross-case and cross-provider identifiers are denied.
10. Invalid or stale state transitions are rejected without partial mutation.
11. A self-review or conflicted review is rejected.
12. Sensitive fields are absent from every response, including errors and logs.
13. Audit insertion failure prevents the privileged state change.
14. Audit records cannot be modified or deleted by API roles.
15. A service-role query cannot return rows outside the exact target and field allowlist.

Do not create placeholder tests that claim these operations exist before endpoints are implemented. The existing local Auth harness proves role lookup and role separation only; it does not prove any business operation, audit behavior or privacy boundary.

## 7. Decisions still requiring owner policy

The following remain closed by default and block the corresponding capability:

1. **Evidence review:** May moderators or administrators view/download original verification documents? Are previews/redaction required? What access events must be logged?
2. **Guest contact disclosure:** Is any exceptional moderator/administrator access to guest name, email, phone or message ever permitted? If yes, define case types, purpose, approval and audit.
3. **Property/provider suspension:** Who may suspend/reactivate, on what grounds, with what notice, appeal and reinstatement process?
4. **Conflict of interest:** Confirm the proposed rule excluding a reviewer who is the provider, reporter or subject of a case; define any additional relationships that create a conflict.
5. **Report handling:** Confirm moderator authority to resolve/dismiss reports and whether any report category must be escalated to an administrator.
6. **Audit visibility:** Confirm whether administrators may inspect all metadata-only audit events or only scoped events; define retention and export restrictions.
7. **Catalogue governance:** Identify authoritative location data sources, who approves updates, and whether administrators may maintain amenities/locations.
8. **Review assignment:** Adopt the shared-queue model: moderators see eligible cases, claim one atomically, and release only their own claim. No automatic expiry. An active administrator may force-release a stalled eligible claim back to the queue with a mandatory reason and audit event; this does not grant the administrator review or decision rights.

Until each decision is recorded, the related operation remains denied. This document deliberately does not invent policy on the owner's behalf.

## 8. Implementation sequence

1. Resolve the owner-policy questions above and update this matrix/ADR.
2. Freeze stable action codes, target types and audit context allowlists.
3. Implement one operation family at a time, beginning with the least privacy-sensitive workflow.
4. Keep the local-only authorization test probe isolated from production deployable Edge Functions; never deploy the test probe.
5. Add endpoint-specific positive/negative tests and verify response field allowlists.
6. Independently review SQL privileges, RLS behavior, service-role query scope, audit atomicity and failure handling.
7. Keep hosted configuration, hosted migrations, role assignment, deployment and merge behind their separate approval gates.

**Current implementation status:** The local-only `main` implementation now includes shared-queue assignment metadata, service-role-only transactional claim/release/administrator force-release RPCs, and the authenticated `cityhaus-review-queue` Edge Function for minimal queue summaries and those claim operations. The SQL assertions cover first-claim-wins, claimant-only release, direct self-review denial, force-release reason auditing and RPC execute grants. CI verification of this batch is in progress. The function is not deployed; no hosted migration has been applied. Full case-detail review, decisions, evidence access, guest-contact disclosure, audit reading and broader administrator operations remain disabled pending their separate policies.
