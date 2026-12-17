# Inherited KONAM and KAP Policies

**Project:** CityHaus  
**Repository:** https://github.com/Konam-Automation-Platform/CityHaus  
**Parent structure:** Konam Automation Platform (KAP)  
**Status:** Project adoption baseline; local owner confirmation remains required.

This document identifies the parent policies inherited by this project. The parent repositories remain authoritative; this file records links and local implementation, not duplicate policy text.

## 1. Governance hierarchy

Applicable requirements flow from law, binding contracts and other applicable legal instruments, then KONAM parent governance, KAP structure governance, and this project's local implementation. A lower level may add stricter controls but must not silently weaken a higher-level requirement. Where a conflict or uncertainty exists, pause the affected non-urgent action and escalate to the appropriate authority.

## 2. Parent-level policies

| Policy ID | Authoritative document |
|---|---|
| KONAM-CHARTER-001 | [Group Charter](https://github.com/Konam-Solutions/konam/blob/main/governance/GROUP_CHARTER.md) |
| KONAM-POL-001 | [Global Principles](https://github.com/Konam-Solutions/konam/blob/main/governance/GLOBAL_PRINCIPLES.md) |
| KONAM-GOV-002 | [Policy Inheritance Model](https://github.com/Konam-Solutions/konam/blob/main/governance/POLICY_INHERITANCE_MODEL.md) |
| KONAM-POL-002 | [Group Governance Policy](https://github.com/Konam-Solutions/konam/blob/main/governance/GROUP_GOVERNANCE_POLICY.md) |
| KONAM-GOV-003 | [Delegation and Authority](https://github.com/Konam-Solutions/konam/blob/main/governance/DELEGATION_AND_AUTHORITY.md) |
| Policy catalogue | [KONAM Policy Register](https://github.com/Konam-Solutions/konam/blob/main/governance/POLICY_REGISTER.md) |

## 3. KAP structure-level policies

- [KAP Structure Governance](https://github.com/Konam-Automation-Platform/automation-business-control-centre/blob/main/docs/governance/STRUCTURE_GOVERNANCE.md)
- [KAP Inherited Policies](https://github.com/Konam-Automation-Platform/automation-business-control-centre/blob/main/docs/governance/INHERITED_POLICIES.md)

These establish the KAP-specific operating model, AI-agent boundaries, project/repository governance, security, verification, escalation and reserved decisions.

## 4. Project-specific application

- **Purpose and scope:** PNG accommodation marketplace connecting guests with hosts offering rooms and spaces.
- **Project scope:** Public accommodation discovery, provider onboarding, listings, enquiries/reservation requests, verification and moderation. Payments are offline with no integrated payments in Phase 1.
- **Data and privacy:** Provider identity and verification evidence, contact details, property information, reservation enquiries and uploaded images. Restrict verification evidence; use least privilege, data minimization, secure storage and retention controls.
- **Mandatory local controls:** No integrated payments or financial commitments in Phase 1. Public browsing does not imply unreviewed listing publication. Providers cannot self-approve. Verification evidence remains private. Enforce approved upload limits and allowed types; no production migrations, deployments or paid services without approval.
- **Dependencies and integration constraints:** Treat property publication, verification decisions and handling of identity evidence as controlled operations. Do not infer payment capability or booking confirmation from enquiry/reservation-request functionality.

## 5. Inheritance maintenance

1. Keep this file's policy IDs and links aligned with the authoritative parent register.
2. Review impact when a parent or KAP policy is revised.
3. Record the version reviewed and the local implementation evidence in `PROJECT_GOVERNANCE.md`.
4. Do not create local exceptions to higher-level requirements. Submit any requested exception through the authorized parent process.
5. Treat repository commits, agent output and successful CI as evidence of work, not as governance approval.

## 6. Open governance assignments

Named project owners, formal approval roles, financial thresholds and review cadence must be confirmed by the relevant authority. Until assigned, mark them unassigned and escalate decisions requiring that authority rather than inventing it.


## KAP structure policies

This project also inherits the following KAP structure-level governance documents:

| Policy ID | Version | Authoritative source |
|---|---:|---|
| KAP-GOV-001 | 1.0 | [KAP Inherited Policies](https://github.com/Konam-Automation-Platform/automation-business-control-centre/blob/main/docs/governance/INHERITED_POLICIES.md) |
| KAP-GOV-002 | 1.0 | [KAP Structure Governance](https://github.com/Konam-Automation-Platform/automation-business-control-centre/blob/main/docs/governance/STRUCTURE_GOVERNANCE.md) |
