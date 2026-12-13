# CityHaus local Auth authorization integration harness

**Scope:** Disposable local Supabase only. This harness is not a production staff endpoint and is not deployed.

## What it exercises

The integration test creates temporary users through the local Supabase Auth Admin API, creates matching temporary \`profiles\` rows, signs in through local Auth, and calls the shared authorization helper with the issued access token.

It verifies:

- fresh Auth \`getUser(accessToken)\` data is the source of role membership;
- \`user_metadata.cityhaus_roles\` cannot grant moderator or administrator access;
- moderator and administrator roles are independent and exact;
- suspended profiles are denied even when Auth metadata grants a role;
- revoking a role in Auth is effective on the next authorization check while reusing the previously issued access token;
- the actor profile ID is derived from the fresh Auth user's ID, not a caller-supplied actor ID;
- Auth and profile lookup failures fail closed;
- the service-role profile lookup is narrowly selected and filtered to the fresh Auth user's own profile ID.

## Isolation and secrets

- CI starts a disposable Supabase stack, applies repository migrations locally, and obtains the local URL and test keys from \`supabase status\`.
- All created Auth users and profile rows are deleted in a \`finally\` cleanup block.
- The service-role key is read only from the disposable local stack and is never committed, printed, or used against a hosted project.
- No hosted project, migration, Auth account, role, RLS policy, grant, Storage bucket, secret, or deployment is changed.
- The test uses a pinned \`@supabase/supabase-js\` version.

## Important coverage limits

This harness exercises the shared server-side authorization helper against real local Supabase Auth and Postgres. It does **not** test the Supabase Edge Gateway's \`verify_jwt\` behavior, a deployed Edge Function, any staff business operation, audit writes, guest-contact visibility, evidence access, or broad service-role query safety. Those require a separately reviewed staff-operation inventory and endpoint-specific tests before staff endpoints are enabled.
