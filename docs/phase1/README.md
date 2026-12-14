# CityHaus Phase 1 — Supabase Database Foundation

Issue: #1 · Branch: `phase1/supabase-db-foundation` · Baseline: consolidated owner-approved Database and Backend Specification v1.0 reconstruction (Batches 1–13).

## Current status — 10 December 2026

The owner has approved the retained specification and policy baseline. The original lost specification has not been recovered; the current v1.0 document is an explicitly identified reconstruction, now reconciled with the approved decisions.

| Area | Status |
|---|---|
| Repository assessment and preparation package | Completed |
| 11-table inventory and relationship baseline | Owner-approved |
| Technical schema/security recommendations (Batch 12) | Owner-approved |
| Outstanding policy decisions (Batch 13) | Owner-approved |
| Consolidated specification and decision register | Reconciled in this PR |
| Migration-ready exact SQL definitions | Engineering refinement and review required |
| SQL migrations | Not created |
| RLS policies and explicit grants | Not implemented |
| Storage buckets/policies | Not implemented |
| Trusted anonymous functions and admin operations | Not implemented |
| CityHaus-specific anon/provider/admin security tests | Not implemented |
| Supabase local stack | Not run; Docker unavailable in recorded preparation environment |
| Hosted Supabase / deployment | Not selected, modified or deployed |

## Documents

- `repository-assessment.md` — repository and compatibility findings
- `schema-decision-register.md` — historical questions reconciled with Batches 11–13
- `security-requirements.md` — security requirements and test expectations
- `rls-policy-matrix.md` — policy matrix template to complete against the implementation
- `test-strategy.md` — test-case register and validation strategy
- `setup-and-validation.md` — local migration conventions and validation instructions
- `specification-reconciliation.md` — historical reconciliation plus final approval update
- `../specifications/database-backend-specification-v1.0-draft.md` — consolidated owner-approved specification reconstruction

## Authorization boundary

Specification approval is documentation approval only. It does not authorize implementation. Do not write/apply SQL migrations, RLS/grants, Storage policies, trusted functions, hosted Auth/SMTP configuration, hosted Supabase changes, deployment, paid services or destructive operations until separate explicit owner authorization is recorded. Hosted migrations and production deployment require separate approvals.

Generic fixture self-tests do not prove CityHaus security. No CityHaus-specific behavioral test may be reported as passed until it runs against the actual CityHaus schema and trusted operations.
