// Fresh-auth authorization helper for trusted CityHaus server operations.
// The auth client must use the publishable/anon key and call getUser(accessToken).
// The profile client is server-only and may use the service-role key.
// Never pass a decoded JWT user or cached session user to this helper.

import { hasCityHausRole } from "./cityhaus-roles.mjs";

export async function authorizeCityHausStaff({
  authClient,
  accessToken,
  requiredRole,
  profileClient,
}) {
  if (
    typeof accessToken !== "string" ||
    accessToken.length === 0 ||
    !["moderator", "administrator"].includes(requiredRole)
  ) {
    return { ok: false, reason: "invalid_request" };
  }

  let authResult;
  try {
    authResult = await authClient.auth.getUser(accessToken);
  } catch {
    return { ok: false, reason: "auth_lookup_failed" };
  }

  const authUser = authResult?.data?.user;
  if (authResult?.error || !authUser || typeof authUser.id !== "string") {
    return { ok: false, reason: "auth_lookup_failed" };
  }

  if (!hasCityHausRole(authUser, requiredRole)) {
    return { ok: false, reason: "role_required" };
  }

  let profileResult;
  try {
    // Service-role access bypasses RLS. Keep this lookup explicitly scoped
    // to the subject returned by the fresh Auth getUser() response.
    profileResult = await profileClient
      .from("profiles")
      .select("id,account_status")
      .eq("id", authUser.id)
      .maybeSingle();
  } catch {
    return { ok: false, reason: "profile_lookup_failed" };
  }

  const profile = profileResult?.data;
  if (
    profileResult?.error ||
    !profile ||
    profile.id !== authUser.id ||
    profile.account_status !== "active"
  ) {
    return { ok: false, reason: "active_profile_required" };
  }

  return {
    ok: true,
    actorProfileId: authUser.id,
    role: requiredRole,
  };
}
