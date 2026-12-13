// Pure parser for CityHaus staff roles.
// Callers MUST pass app_metadata from a fresh server-side Auth getUser() result.
// Never pass JWT-decoded claims, cached session users, or user_metadata here.

const ALLOWED_CITYHAUS_ROLES = new Set(["moderator", "administrator"]);

export function cityHausRolesFromAppMetadata(appMetadata) {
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

export function hasCityHausRole(appMetadata, requiredRole) {
  if (
    typeof requiredRole !== "string" ||
    !ALLOWED_CITYHAUS_ROLES.has(requiredRole)
  ) {
    return false;
  }

  return cityHausRolesFromAppMetadata(appMetadata).includes(requiredRole);
}
