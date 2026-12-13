import { hasCityHausRole } from "./cityhaus-roles.mjs";

export type StaffAuthorizationResult =
  | { authorized: true; actorId: string }
  | { authorized: false; status: 401 | 403 | 503; reason: string };

type AuthUserResult = {
  data?: { user?: { id?: string; app_metadata?: unknown } | null };
  error?: unknown;
};

type ProfileStatusResult = {
  status?: string | null;
  error?: unknown;
};

export async function authorizeCityHausStaffRequest(input: {
  accessToken: string;
  requiredRole: "moderator" | "administrator";
  getUser: (accessToken: string) => Promise<AuthUserResult>;
  getProfileStatus: (profileId: string) => Promise<ProfileStatusResult>;
}): Promise<StaffAuthorizationResult> {
  let authResult: AuthUserResult;
  try {
    authResult = await input.getUser(input.accessToken);
  } catch {
    return { authorized: false, status: 401, reason: "auth_lookup_failed" };
  }

  const user = authResult?.data?.user;
  if (authResult?.error || !user || typeof user.id !== "string" || !user.id) {
    return { authorized: false, status: 401, reason: "auth_user_unavailable" };
  }

  if (!hasCityHausRole(user, input.requiredRole)) {
    return { authorized: false, status: 403, reason: "required_role_missing" };
  }

  let profileResult: ProfileStatusResult;
  try {
    profileResult = await input.getProfileStatus(user.id);
  } catch {
    return { authorized: false, status: 503, reason: "profile_lookup_failed" };
  }

  if (profileResult?.error) {
    return { authorized: false, status: 503, reason: "profile_lookup_failed" };
  }
  if (profileResult?.status !== "active") {
    return { authorized: false, status: 403, reason: "profile_not_active" };
  }

  return { authorized: true, actorId: user.id };
}
