# CityHaus Authorization Contract — ADR-001

**Status:** Accepted design baseline for local implementation preparation  
**Decision:** Server-controlled Supabase Auth `app_metadata` for privileged staff roles; no additional core database table  
**Scope:** Moderator and administrator authorization; provider identity remains relational  
**Boundary:** No hosted Auth, database, Storage, secret, deployment or merge operation is authorized by this document.

## 1. Decision

Use a namespaced `cityhaus_roles` string array in the Supabase Auth user's server-controlled `app_metadata`:

```json
{
  "cityhaus_roles": ["moderator"]
}
```

Allowed values are exactly:
- `moderator`
- `administrator`

A user may have both roles only if that is explicitly granted. The application must not infer one role from the other.

This keeps the approved Phase 1 core schema at exactly 11 tables. It avoids adding a role-membership table and does not create a client-writable role field.

Provider status is not an Auth role. Provider identity and ownership continue to derive from the authenticated user's `auth.uid()` → `profiles.id` → unique `provider_profiles.profile_id` relationship. Ordinary account holders have no staff role.

## 2. Why app_metadata

Supabase documents that users can change `user_metadata` themselves, so it must never be used for authorization. `app_metadata` is server-controlled and can be changed through trusted administrative Auth APIs. Supabase also documents that access tokens are stateless and already-issued JWTs remain valid until expiry; token claims can therefore be stale after a role change.

**Therefore the decisive rule is: never authorize a moderator or administrator action from `app_metadata` decoded out of the caller's access token, `getSession()`, cached `currentUser`, or a locally verified JWT claim.**

Every privileged request must:
1. Require a valid signed-in user JWT. Edge Function JWT verification remains enabled.
2. Resolve the caller to a fresh Auth user record by calling `auth.getUser(accessToken)` (or the equivalent server-side Auth API request). Do not use the user object cached in the client session.
3. Read `cityhaus_roles` only from that fresh server-returned user's `app_metadata`.
4. Require the exact role for the requested operation; deny unknown roles, malformed metadata, missing metadata, inactive/closed/suspended application profiles, or Auth lookup errors.
5. Derive the actor profile ID from the fresh Auth user's ID and verify its `profiles.account_status` is `active`.
6. Perform only the operation's explicit allowlisted reads/writes. A role check does not grant blanket access to every table or field.

If Auth is unavailable, times out, returns no user, or returns malformed metadata, privileged operations fail closed. Do not cache staff-role decisions across requests. A request already authorized and in flight when a role is revoked may finish; every subsequent request must observe the current Auth record.

## 3. Edge Function execution boundary

- Staff-only operations are exposed through authenticated Supabase Edge Functions (or an equivalently reviewed trusted server runtime).
- Require a user JWT and keep platform JWT verification enabled. Do not use unauthenticated mode for staff operations.
- Resolve current user metadata with `getUser()`; do not rely on `getClaims()` alone for current role membership. A locally verified JWT proves token validity, not that its embedded role metadata is still current.
- Prefer the caller-scoped Supabase client for ordinary user operations so RLS remains effective.
- Use a service-role/admin client only inside trusted server code where a narrowly scoped operation requires bypassing RLS. The service-role key must never reach a browser/mobile client.
- Every service-role query must explicitly constrain the target row, provider ownership, case assignment (if introduced), selected columns and permitted state transition. Service role bypasses RLS; it does not replace application authorization.
- Never expose generic table, SQL, arbitrary filter, arbitrary update, or arbitrary Storage-path endpoints.
- Do not accept caller-supplied actor IDs, reviewer IDs, role arrays, provider IDs or audit actor IDs as authoritative. Derive these server-side.

## 4. Role lifecycle and provisioning

### 4.1 Bootstrap and administrator lifecycle

- No public or client-callable bootstrap endpoint exists.
- The first administrator is provisioned out-of-band by the verified Supabase project owner through the Supabase Dashboard/Auth administration process after the production project and owner identity are independently confirmed.
- Record the bootstrap in the controlled operational/security change record. The first administrator must not be able to create or promote another administrator through the application.
- Administrator promotion, demotion and recovery remain owner-controlled out-of-band operations. This prevents an administrator from silently creating a second permanent root of trust.
- Loss of all administrator access is recovered by the project owner through the Auth administrative control plane, not through a self-service application backdoor.
- The project owner must maintain a secure recovery path for the Supabase account and its MFA. No credentials, user IDs or recovery secrets are stored in this repository.

### 4.2 Moderator lifecycle

- An active administrator may grant or revoke the `moderator` role through a narrowly scoped trusted operation.
- The operation fetches the target user from Auth, preserves unrelated `app_metadata` keys, changes only the `cityhaus_roles` field, and writes the new metadata through the Auth Admin API.
- The caller's administrator role is freshly revalidated for every role-management request.
- A moderator cannot grant or revoke any staff role.
- The application cannot assign or revoke `administrator`; only the project owner can do so out-of-band.
- Role changes are recorded in the operational/security change record and in the application audit log when a trusted actor/target/action can be represented safely. The exact audit action/target allowlist must be finalized before implementing that log write.
- Do not delete unrelated Auth metadata or overwrite provider identity, OAuth, or other integration metadata when changing CityHaus roles.

### 4.3 Revocation behavior

A role change does not rewrite JWTs already issued to a user. That is why every privileged operation performs a fresh Auth user lookup. Revocation takes effect for the next request that completes this fresh check; it does not retroactively cancel an operation already in flight.

Do not add moderator/admin role checks to RLS policies using JWT `app_metadata` claims. A stale token could retain a revoked role until expiry. Staff-only data access must remain behind the fresh-check trusted operation boundary until a separately reviewed, revocation-safe database authorization mechanism is approved.

## 5. Role and capability rules

| Capability | Anonymous | Account holder | Provider | Moderator | Administrator |
|---|---:|---:|---:|---:|---:|
| Public approved-listing projection | Yes | Yes | Yes | Yes | Yes |
| Own profile operations | No | Own only | Own only | Own only | Own only |
| Own provider records | No | No | Own only | Only if also a provider | Only if also a provider |
| Provider moderation decisions | No | No | No | Yes, trusted operation; no self-review | Only if explicitly delegated and audited |
| Verification review | No | No | No | Yes, trusted operation; evidence access separately gated | Only as explicitly required |
| Report review | No | No | No | Yes, trusted operation; reporter privacy protected | Only as explicitly required |
| Role provisioning | No | No | No | No | Moderator grants/revokes only |
| Administrator promotion/recovery | No | No | No | No | Project owner out-of-band only |
| Direct base-table access to staff/private data | No | No | No | No | No; use allowlisted trusted operations |
| Audit-log mutation | No | No | No | No | No |

Moderator access to guest contact details is not granted by this contract. Administrator access to all guest, reporter or evidence data is not automatic. Those remain field/case-specific decisions and must be explicitly authorized before an endpoint is built.

## 6. Provider authorization remains relational

- Resolve the JWT subject to `profiles.id` using the existing FK to `auth.users(id)`.
- Resolve the provider record through `provider_profiles.profile_id`.
- Use this mapping for provider RLS ownership predicates and trusted operations.
- No provider role is stored in `app_metadata`; the existence and status of the relational provider profile determine provider capabilities.
- Provider account status must be checked against the database for sensitive operations. A stale JWT cannot override a suspended/closed profile.
- A caller-supplied provider ID is a selector at most, never proof of ownership.

## 7. Local test requirements

### 7.1 Pure role parser tests

A dependency-free role parser may be shared by Edge Functions. Its input is exclusively the fresh Auth user's `app_metadata` object. Unit tests must prove:
- exact `moderator` and `administrator` values are recognized;
- `user_metadata`-shaped data does not grant a role;
- missing, null, malformed or non-array `cityhaus_roles` fails closed;
- unknown role strings are ignored and never elevate;
- a moderator does not satisfy an administrator check;
- prototype/inherited properties do not grant roles.

These unit tests validate parsing only, not freshness or request authentication.

### 7.2 Edge Function integration tests (required before enabling staff endpoints)

Against disposable local Supabase Auth:
- user-supplied `user_metadata.cityhaus_roles` cannot grant staff access;
- a normal user with no `app_metadata.cityhaus_roles` is denied;
- a moderator can perform only moderator allowlisted actions;
- a moderator cannot call administrator role-management operations;
- a moderator cannot promote themselves or another user;
- an administrator can grant/revoke moderator only;
- administrator promotion/revocation is unavailable through application endpoints;
- a revoked moderator's old access token is denied on the next privileged request because the function fetches current Auth user metadata;
- Auth lookup failure/timeout denies access;
- inactive/suspended/closed `profiles` rows deny staff actions even if Auth metadata contains a staff role;
- spoofed actor, reviewer, provider and target ownership IDs are ignored or rejected;
- service-role operations cannot read or mutate rows outside their explicit case/provider/field scope;
- direct anon/authenticated table grants and policies remain least-privilege;
- no staff role is trusted from a JWT claim in RLS.

### 7.3 Existing database baseline

The current `supabase/tests/schema/core_schema_assertions.sql` already checks forced RLS, absence of client policies and absence of anon/authenticated table privileges on all 11 core tables. Extend it to assert that the public schema contains exactly the 11 approved base tables, preventing accidental introduction of a twelfth public table for role membership.

## 8. Non-goals and unresolved gates

This decision does not authorize:
- hosted Auth metadata changes or role assignment;
- adding any table or migration;
- creating Edge Functions, RLS policies, grants, RPCs or Storage policies;
- selecting moderator guest-contact visibility or unrestricted administrator data access;
- choosing MFA/AAL requirements, session lifetime, token expiry or password policy;
- finalizing audit action/target/context allowlists;
- deciding evidence download/preview, retention or deletion rules;
- deployment, paid services or merge.

Before implementation, separately approve the trusted runtime and secret-management design, staff operation inventory, exact field-level moderator/admin access, audit allowlists and local integration-test harness. All implementation and verification must run against disposable local Supabase only until hosted work is explicitly authorized.

## 9. References

- Supabase User Management: `app_metadata` is server-controlled; `user_metadata` is user-editable; already-issued JWTs are stateless and remain valid until expiry.
- Supabase SSR client guidance: `getUser()` makes a network request for the current Auth user record; cached session user data is not a fresh authorization source.
- Supabase Securing Edge Functions: user-authenticated functions can use a caller-scoped client and a service-role client; service-role access bypasses RLS and requires explicit row scoping.

See the Supabase documentation links in the accompanying project review and the linked official references in the PR discussion.
