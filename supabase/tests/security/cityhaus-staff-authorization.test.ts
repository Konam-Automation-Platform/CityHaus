import assert from "node:assert/strict";
import { authorizeCityHausStaffRequest } from "../../functions/_shared/cityhaus-staff-authorization.ts";

Deno.test("Auth lookup exception fails closed", async () => {
  const result = await authorizeCityHausStaffRequest({
    accessToken: "test-token",
    requiredRole: "moderator",
    getUser: async () => { throw new Error("Auth unavailable"); },
    getProfileStatus: async () => ({ status: "active" }),
  });
  assert.deepEqual(result, {
    authorized: false,
    status: 401,
    reason: "auth_lookup_failed",
  });
});

Deno.test("Auth API error or missing user fails closed", async () => {
  for (const getUser of [
    async () => ({ error: new Error("lookup failed"), data: { user: null } }),
    async () => ({ data: { user: null } }),
  ]) {
    const result = await authorizeCityHausStaffRequest({
      accessToken: "test-token",
      requiredRole: "moderator",
      getUser,
      getProfileStatus: async () => ({ status: "active" }),
    });
    assert.deepEqual(result.authorized, false);
    if (!result.authorized) assert.deepEqual(result.status, 401);
  }
});

Deno.test("user_metadata cannot grant a staff role", async () => {
  const result = await authorizeCityHausStaffRequest({
    accessToken: "test-token",
    requiredRole: "administrator",
    getUser: async () => ({
      data: { user: { id: "user-1", app_metadata: {}, user_metadata: { cityhaus_roles: ["administrator"] } } },
    }),
    getProfileStatus: async () => ({ status: "active" }),
  });
  assert.deepEqual(result.authorized, false);
  if (!result.authorized) assert.deepEqual(result.status, 403);
});

Deno.test("inactive profiles are denied even when the fresh Auth user has a staff role", async () => {
  const result = await authorizeCityHausStaffRequest({
    accessToken: "test-token",
    requiredRole: "moderator",
    getUser: async () => ({
      data: { user: { id: "user-1", app_metadata: { cityhaus_roles: ["moderator"] } } },
    }),
    getProfileStatus: async () => ({ status: "suspended" }),
  });
  assert.deepEqual(result.authorized, false);
  if (!result.authorized) assert.deepEqual(result.status, 403);
});

Deno.test("profile lookup failures fail closed", async () => {
  const result = await authorizeCityHausStaffRequest({
    accessToken: "test-token",
    requiredRole: "moderator",
    getUser: async () => ({
      data: { user: { id: "user-1", app_metadata: { cityhaus_roles: ["moderator"] } } },
    }),
    getProfileStatus: async () => { throw new Error("database unavailable"); },
  });
  assert.deepEqual(result.authorized, false);
  if (!result.authorized) assert.deepEqual(result.status, 503);
});

Deno.test("administrator does not implicitly satisfy moderator capability", async () => {
  const result = await authorizeCityHausStaffRequest({
    accessToken: "test-token",
    requiredRole: "moderator",
    getUser: async () => ({
      data: { user: { id: "user-1", app_metadata: { cityhaus_roles: ["administrator"] } } },
    }),
    getProfileStatus: async () => ({ status: "active" }),
  });
  assert.deepEqual(result.authorized, false);
  if (!result.authorized) assert.deepEqual(result.status, 403);
});
