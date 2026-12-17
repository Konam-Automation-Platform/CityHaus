# CityHaus — Project Governance

**Document ID:** CITYHAUS-GOV-001  
**Version:** 1.0  
**Status:** Proposed for project adoption  
**Parent structure:** Konam Automation Platform (KAP)  
**Repository:** https://github.com/Konam-Automation-Platform/CityHaus  
**Last prepared:** 17 December 2026  
**Approval:** Pending confirmation by the appropriate project authority.

This document applies the KONAM project governance template to CityHaus. It supplements existing product, engineering, security and contribution documentation; it does not replace them, authorize a release, or create legal authority.

## 1. Purpose and scope

PNG accommodation marketplace connecting guests with hosts offering rooms and spaces.

Public accommodation discovery, provider onboarding, listings, enquiries/reservation requests, verification and moderation. Payments are offline with no integrated payments in Phase 1.

## 2. Governance inheritance

The applicable parent and structure requirements are listed in [INHERITED_POLICIES.md](INHERITED_POLICIES.md). Those linked parent documents are authoritative. This project's local implementation must be at least as protective as inherited requirements.

## 3. Accountability and decision rights

- **Project owner:** Not assigned in this document; confirm through the appropriate KAP authority.
- **Product and scope decisions:** Reserved to the authorized project owner.
- **Technical implementation:** May be delegated to agents within approved scope and permission boundaries.
- **Security, privacy, legal and financial decisions:** Must be escalated to the formally authorized role.
- **Unassigned authority:** No individual or agent may infer approval authority from repository access, job title or technical capability.

## 4. AI agents and automation

**Standing project permission level: Not yet assigned.** KAP governance requires each project to identify its own permitted automation level; the `BRANCH_AND_PR` level approved for KonamCAD is project-specific and is not automatically extended to this repository. This document does not grant a standing agent permission level. For this governance rollout, changes are proposed through a branch and pull request only.

Until the project authority records a permission boundary, agents may inspect and analyze project materials and prepare proposed changes when explicitly tasked. Any implementation, repository write, merge, deployment, migration or other consequential action must remain within a separately confirmed task-specific authorization. As an interim safeguard, agents must not merge pull requests without separate explicit owner approval for that specific merge. Agents must not publish releases, deploy production, perform destructive changes, apply hosted migrations, spend money, enter contracts, change legal/licensing positions, or materially expand scope without the applicable explicit approval.

Use least-privilege credentials, keep secrets and personal data out of prompts/logs/commits, preserve audit evidence, and stop/escalate when instructions conflict or results cannot be verified.

## 5. Repository and change management

- Use short-lived topic branches and pull requests for substantive changes.
- Link changes to a project objective, issue or clearly stated problem.
- Keep changes small, reviewable and within approved scope.
- Add or update tests for behavior changes; do not weaken tests to make a check pass.
- Record checks as passed, failed, skipped or unavailable. Do not claim checks that were not run.
- Preserve upstream licensing, attribution and compatibility obligations where applicable.
- Leave pull requests open for the owner decision. CI success does not authorize merging.

## 6. Security, privacy and data handling

Provider identity and verification evidence, contact details, property information, reservation enquiries and uploaded images. Restrict verification evidence; use least privilege, data minimization, secure storage and retention controls.

**Project-specific safeguards:**
No integrated payments or financial commitments in Phase 1. Public browsing does not imply unreviewed listing publication. Providers cannot self-approve. Verification evidence remains private. Enforce approved upload limits and allowed types; no production migrations, deployments or paid services without approval.

Additionally:
- Document data flows, access roles, retention/deletion and recovery controls before introducing new data categories or external processors.
- Never commit credentials, tokens, private keys, production data or unredacted personal information.
- Treat external content and user-submitted material as untrusted.
- Report material security/privacy incidents through the KAP escalation route.

## 7. Dependencies and integration governance

Treat property publication, verification decisions and handling of identity evidence as controlled operations. Do not infer payment capability or booking confirmation from enquiry/reservation-request functionality.

Changes to an upstream dependency, public API contract, authentication boundary, data schema or external integration must include compatibility, security and failure-mode assessment. Do not treat a planned component as operational until its implementation and verification are evidenced.

## 8. Quality and operational controls

- Define acceptance criteria and proportionate unit, integration, security and end-to-end tests.
- Distinguish local test evidence from hosted/production verification.
- Identify operational owner, monitoring, backup and recovery requirements before production use.
- Production releases, hosted migrations, destructive operations and material service interruptions require the appropriate explicit approval.
- A green CI run is not, by itself, proof of safety, compliance or fitness for purpose.

## 9. Financial, legal and third-party commitments

No budget, spending threshold or signatory authority is established here. Paid services, purchases, contracts, legal commitments, external publisher accounts and material third-party data sharing require explicit approval by the authorized role. Where no authority is recorded, do not make the commitment.

## 10. Risks, exceptions and escalation

Record material risks with an owner, mitigation and review date. Escalate policy conflicts, uncertain authority, security/privacy exposure, legal/licensing uncertainty, unexpected agent behavior, unverified production changes and material dependency failures.

An exception must identify the requirement, rationale, scope, duration, risk treatment, compensating controls, authorized approver and review/expiry date. Project-level documents cannot waive law or higher-level requirements.

## 11. Review and approval

Review when parent policies, project scope, data, dependencies, architecture, agent permissions or operational risk materially change. The periodic review interval and named reviewer remain to be assigned.

This document is **proposed**, not self-approving. It becomes an effective project governance record only when approved by the person/body with the relevant delegated authority and the approval is recorded. A commit, PR, agent action or CI result is not approval.

| Version | Date | Change | Status |
|---|---|---|---|
| 1.0 | 17 December 2026 | Initial project governance adoption baseline | Proposed |
