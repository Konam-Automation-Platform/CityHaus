// Pure parser for CityHaus staff roles.
// Callers MUST pass the fresh user object returned by a server-side Auth getUser() call.
// Never pass a JWT-decoded claim object or a cached client session user.

const ALLOWED_CITYHAUS_ROLES = new Set(["moderator", "administrator"]);

export function cityHausRolesFromAuthUser(authUser) {
  if (
    authUser === null ||
    typeof authUser !== "object" ||
    Array.isArray(authUser) ||
    !Object.hasOwn(authUser, "app_metadata")
  ) {
    return [];
  }

  const appMetadata = authUser.app_metadata;
  if (
    appMetadata === null ||
    typeof appMetadata !== "object" ||
    Array.isArray(appMetadata) ||
    !Object.hasOwn(appMetadata, "cityhaus_roles")
  ) {
    return [];
  }

  const rawRoles = appMetadata.cityhaus_roles;
  if (!Array.isArray(rawRoles)) return [];

  return [...new Set(rawRoles.filter(
    (role) => typeof role === "string" && ALLOWED_CITYHAUS_ROLES.has(role),
  ))].sort();
}

export function hasCityHausRole(authUser, requiredRole) {
  if (
    typeof requiredRole !== "string" ||
    !ALLOWED_CITYHAUS_ROLES.has(requiredRole)
  ) {
    return false;
  }

  return cityHausRolesFromAuthUser(authUser).includes(requiredRole);
}
