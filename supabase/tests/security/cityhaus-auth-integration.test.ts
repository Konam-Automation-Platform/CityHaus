import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import { authorizeCityHausStaff } from "../../functions/_shared/authorize-cityhaus-staff.mjs";

const requiredEnv = (name: string): string => {
  const value = Deno.env.get(name);
  if (!value) throw new Error("Missing required local test environment variable: " + name);
  return value;
};

Deno.test("local Auth integration: fresh roles, revocation, profile status and fail-closed lookups", async () => {
  const url = requiredEnv("SUPABASE_URL");
  const anonKey = requiredEnv("SUPABASE_ANON_KEY");
  const serviceRoleKey = requiredEnv("SUPABASE_SERVICE_ROLE_KEY");

  const admin = createClient(url, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
  });
  const auth = createClient(url, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
  });

  const password = "CityHaus-test-" + crypto.randomUUID() + "-Aa9!";
  const createdUserIds: string[] = [];

  const createAccount = async (
    label: string,
    appRoles: string[],
    userRoles: string[] = [],
    accountStatus = "active",
    trackForCleanup = true,
  ) => {
    const email = "cityhaus-" + label + "-" + crypto.randomUUID() + "@example.invalid";
    const { data, error } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      app_metadata: { cityhaus_roles: appRoles },
      user_metadata: { cityhaus_roles: userRoles },
    });
    if (error || !data.user) throw new Error("createUser failed: " + (error?.message ?? "missing user"));
    const userId = data.user.id;
    if (trackForCleanup) createdUserIds.push(userId);

    const { error: profileError } = await admin.from("profiles").insert({
      id: userId,
      display_name: label,
      account_status: accountStatus,
    });
    if (profileError) throw new Error("profile insert failed: " + profileError.message);

    const { data: sessionData, error: signInError } = await auth.auth.signInWithPassword({
      email,
      password,
    });
    if (signInError || !sessionData.session?.access_token) {
      throw new Error("signIn failed: " + (signInError?.message ?? "missing access token"));
    }
    return { id: userId, accessToken: sessionData.session.access_token };
  };

  try {
    const moderator = await createAccount("moderator", ["moderator"]);
    const administrator = await createAccount("administrator", ["administrator"]);
    const spoofed = await createAccount("metadata-spoof", [], ["administrator", "moderator"]);
    const suspended = await createAccount("suspended-moderator", ["moderator"], [], "suspended");

    const authorize = (account: { id: string; accessToken: string }, role: "moderator" | "administrator") =>
      authorizeCityHausStaff({
        authClient: auth,
        accessToken: account.accessToken,
        requiredRole: role,
        profileClient: admin,
      });

    const moderatorResult = await authorize(moderator, "moderator");
    if (!moderatorResult.ok || moderatorResult.actorProfileId !== moderator.id) {
      throw new Error("Moderator with active profile should be authorized as their own actor.");
    }
    const moderatorAsAdmin = await authorize(moderator, "administrator");
    if (moderatorAsAdmin.ok || moderatorAsAdmin.reason !== "role_required") {
      throw new Error("Moderator must not satisfy administrator authorization.");
    }

    const administratorResult = await authorize(administrator, "administrator");
    if (!administratorResult.ok || administratorResult.actorProfileId !== administrator.id) {
      throw new Error("Explicit administrator with active profile should be authorized.");
    }
    const administratorAsModerator = await authorize(administrator, "moderator");
    if (administratorAsModerator.ok || administratorAsModerator.reason !== "role_required") {
      throw new Error("Administrator must not implicitly receive moderator role.");
    }

    const spoofedResult = await authorize(spoofed, "administrator");
    if (spoofedResult.ok || spoofedResult.reason !== "role_required") {
      throw new Error("user_metadata role spoofing must not grant staff access.");
    }

    const suspendedResult = await authorize(suspended, "moderator");
    if (suspendedResult.ok || suspendedResult.reason !== "active_profile_required") {
      throw new Error("A suspended application profile must deny staff access.");
    }

    // Revoke the role in Auth while retaining the already-issued access token.
    const { error: revokeError } = await admin.auth.admin.updateUserById(moderator.id, {
      app_metadata: { cityhaus_roles: [] },
    });
    if (revokeError) throw new Error("role revocation failed: " + revokeError.message);

    const revokedWithOldToken = await authorize(moderator, "moderator");
    if (revokedWithOldToken.ok || revokedWithOldToken.reason !== "role_required") {
      throw new Error("Old access token must not preserve a revoked staff role after fresh getUser().");
    }

    const failedAuth = await authorizeCityHausStaff({
      authClient: { auth: { getUser: async () => ({ data: { user: null }, error: new Error("Auth unavailable") }) } },
      accessToken: "syntactically-present-but-lookup-fails",
      requiredRole: "moderator",
      profileClient: admin,
    });
    if (failedAuth.ok || failedAuth.reason !== "auth_lookup_failed") {
      throw new Error("Auth lookup failure must fail closed.");
    }

    const failedProfile = await authorizeCityHausStaff({
      authClient: { auth: { getUser: async () => ({ data: { user: { id: moderator.id, app_metadata: { cityhaus_roles: ["moderator"] } } }, error: null }) } },
      accessToken: "test-token",
      requiredRole: "moderator",
      profileClient: { from: () => ({ select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: null, error: new Error("database unavailable") }) }) }) }) },
    });
    if (failedProfile.ok || failedProfile.reason !== "active_profile_required") {
      throw new Error("Profile lookup failure must fail closed.");
    }

    // Exercise the actual local Edge Function, not just the shared authorization helper.
    const queueModerator = await createAccount("queue-moderator", ["moderator"], [], "active", false);
    const queueCompetitor = await createAccount("queue-competitor", ["moderator"], [], "active", false);
    const queueAdministrator = await createAccount("queue-administrator", ["administrator"], [], "active", false);
    const queueProvider = await createAccount("queue-provider", [], [], "active", false);

    const { data: queueLocation, error: locationError } = await admin
      .from("locations")
      .insert({ name: "CI Queue Province " + crypto.randomUUID(), location_type: "province" })
      .select("id")
      .single();
    if (locationError || !queueLocation) throw new Error("Queue test location setup failed.");

    const { data: queueProviderProfile, error: providerError } = await admin
      .from("provider_profiles")
      .insert({
        profile_id: queueProvider.id,
        provider_type: "individual",
        public_display_name: "CI Queue Provider",
      })
      .select("id")
      .single();
    if (providerError || !queueProviderProfile) throw new Error("Queue test provider setup failed.");

    const { data: queueProperty, error: propertyError } = await admin
      .from("properties")
      .insert({
        provider_profile_id: queueProviderProfile.id,
        location_id: queueLocation.id,
        title: "CI Shared Queue Property",
        description: "Disposable local queue test fixture",
        property_type: "guesthouse",
        price_amount: 120,
        pricing_basis: "per_night",
        capacity: 2,
        moderation_status: "submitted",
        publication_status: "inactive",
      })
      .select("id")
      .single();
    if (propertyError || !queueProperty) throw new Error("Queue test property setup failed.");

    const { error: verificationError } = await admin.from("verification_records").insert({
      provider_profile_id: queueProviderProfile.id,
      verification_type: "individual",
      status: "pending",
      evidence_objects: [{ name: "private-evidence-fixture.pdf" }],
    });
    if (verificationError) throw new Error("Queue test verification setup failed.");

    const { error: reportError } = await admin.from("reports").insert({
      property_id: queueProperty.id,
      reporter_profile_id: queueProvider.id,
      reason_code: "other",
      explanation: "Private CI-only report explanation",
      status: "new",
    });
    if (reportError) throw new Error("Queue test report setup failed.");

    const functionUrl = url.replace(/\/$/, "") + "/functions/v1/cityhaus-review-queue";
    const callQueue = (token: string, method: "GET" | "POST", body?: Record<string, unknown>) =>
      fetch(functionUrl, {
        method,
        headers: {
          Authorization: "Bearer " + token,
          apikey: anonKey,
          "Content-Type": "application/json",
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });

    const queueResponse = await callQueue(queueModerator.accessToken, "GET");
    if (!queueResponse.ok) throw new Error("Moderator could not read the shared queue.");
    const queuePayload = await queueResponse.json() as { cases?: Array<Record<string, unknown>> };
    const queueJson = JSON.stringify(queuePayload);
    const propertyCase = queuePayload.cases?.find((item) => item.caseId === queueProperty.id);
    if (!propertyCase || propertyCase.claimed !== false) {
      throw new Error("Shared queue did not return the eligible unclaimed property summary.");
    }
    if (
      queueJson.includes("private-evidence-fixture.pdf") ||
      queueJson.includes("Private CI-only report explanation") ||
      queueJson.includes("reporter_profile_id") ||
      queueJson.includes("evidence_objects") ||
      queueJson.includes("guest_email") ||
      queueJson.includes("guest_phone")
    ) {
      throw new Error("Shared queue summary exposed a sensitive field.");
    }

    const administratorQueueResponse = await callQueue(queueAdministrator.accessToken, "GET");
    if (administratorQueueResponse.status !== 403) {
      throw new Error("Administrator without moderator role must not view the moderator queue.");
    }

    const spoofedActorResponse = await callQueue(queueModerator.accessToken, "POST", {
      action: "claim",
      caseType: "property",
      caseId: queueProperty.id,
      actorProfileId: queueProvider.id,
    });
    if (spoofedActorResponse.status !== 400) {
      throw new Error("Caller-supplied actor ID must be rejected.");
    }

    const claimResponse = await callQueue(queueModerator.accessToken, "POST", {
      action: "claim",
      caseType: "property",
      caseId: queueProperty.id,
    });
    if (!claimResponse.ok) throw new Error("First moderator could not claim the property.");

    const competingClaim = await callQueue(queueCompetitor.accessToken, "POST", {
      action: "claim",
      caseType: "property",
      caseId: queueProperty.id,
    });
    if (competingClaim.status !== 409) throw new Error("A second moderator claimed an already claimed case.");

    const wrongRelease = await callQueue(queueCompetitor.accessToken, "POST", {
      action: "release",
      caseType: "property",
      caseId: queueProperty.id,
    });
    if (wrongRelease.status !== 409) throw new Error("A non-claimant released another moderator's case.");

    const ownRelease = await callQueue(queueModerator.accessToken, "POST", {
      action: "release",
      caseType: "property",
      caseId: queueProperty.id,
    });
    if (!ownRelease.ok) throw new Error("Current claimant could not release their own case.");

    const reclaim = await callQueue(queueModerator.accessToken, "POST", {
      action: "claim",
      caseType: "property",
      caseId: queueProperty.id,
    });
    if (!reclaim.ok) throw new Error("Moderator could not reclaim the released case.");

    const missingRecoveryReason = await callQueue(queueAdministrator.accessToken, "POST", {
      action: "force_release",
      caseType: "property",
      caseId: queueProperty.id,
    });
    if (missingRecoveryReason.status !== 400) {
      throw new Error("Administrator recovery must require a reason.");
    }

    const recovery = await callQueue(queueAdministrator.accessToken, "POST", {
      action: "force_release",
      caseType: "property",
      caseId: queueProperty.id,
      reason: "Local integration test recovery",
    });
    if (!recovery.ok) throw new Error("Administrator could not force-release a stalled case.");

    const { data: queueAudit, error: queueAuditError } = await admin
      .from("admin_audit_logs")
      .select("action,context")
      .eq("target_id", queueProperty.id)
      .in("action", ["review_case_claimed", "review_case_released", "review_case_force_released"]);
    if (queueAuditError || !queueAudit || queueAudit.length < 4) {
      throw new Error("Queue claim/release actions were not fully audited.");
    }
    if (!queueAudit.some((entry) => entry.action === "review_case_force_released" &&
      entry.context?.reason === "Local integration test recovery")) {
      throw new Error("Administrator recovery reason was not preserved in the audit log.");
    }
  } finally {
    if (createdUserIds.length > 0) {
      const { error: profileDeleteError } = await admin.from("profiles").delete().in("id", createdUserIds);
      if (profileDeleteError) throw new Error("test profile cleanup failed: " + profileDeleteError.message);
      for (const userId of createdUserIds) {
        const { error } = await admin.auth.admin.deleteUser(userId);
        if (error) throw new Error("test Auth user cleanup failed: " + error.message);
      }
    }
  }
});
