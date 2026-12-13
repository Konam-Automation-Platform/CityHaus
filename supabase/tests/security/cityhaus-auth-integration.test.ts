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
    createdUserIds.push(userId);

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
        // An untrusted caller-supplied actor ID is intentionally not part of the contract.
        actorProfileId: "00000000-0000-0000-0000-000000000000",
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
