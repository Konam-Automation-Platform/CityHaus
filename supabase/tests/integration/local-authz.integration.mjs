// Integration tests against the disposable local Supabase Auth and Functions stack.
// Never point these tests at a hosted project.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";

const baseUrl = process.env.SUPABASE_URL;
const anonKey = process.env.SUPABASE_ANON_KEY;
const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
const password = "Local-CityHaus-Test-Password-2026!";

for (const [name, value] of Object.entries({ SUPABASE_URL: baseUrl, SUPABASE_ANON_KEY: anonKey, SUPABASE_SERVICE_ROLE_KEY: serviceRoleKey })) {
  if (!value) throw new Error(`Missing required local test environment variable: ${name}`);
}
if (!/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(baseUrl)) {
  throw new Error(`Refusing to run against non-local Supabase URL: ${baseUrl}`);
}

async function request(path, { method = "GET", key = anonKey, bearer = key, body, headers = {} } = {}) {
  const response = await fetch(`${baseUrl}${path}`, {
    method,
    headers: {
      apikey: key,
      Authorization: `Bearer ${bearer}`,
      ...(body === undefined ? {} : { "Content-Type": "application/json" }),
      ...headers,
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const text = await response.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  return { status: response.status, data };
}

async function createUser(label, { appRoles = [], userRoles = [] } = {}) {
  const email = `cityhaus-${label}-${randomUUID()}@example.test`;
  const created = await request("/auth/v1/admin/users", {
    method: "POST",
    key: serviceRoleKey,
    bearer: serviceRoleKey,
    body: {
      email,
      password,
      email_confirm: true,
      app_metadata: { cityhaus_roles: appRoles },
      user_metadata: { cityhaus_roles: userRoles },
    },
  });
  assert.equal(created.status, 200, `create user failed: ${JSON.stringify(created.data)}`);
  const userId = created.data.id;
  const profile = await request("/rest/v1/profiles", {
    method: "POST",
    key: serviceRoleKey,
    bearer: serviceRoleKey,
    headers: { Prefer: "return=minimal" },
    body: {
      id: userId,
      display_name: `Local test ${label}`,
      account_status: label === "suspended" ? "suspended" : "active",
    },
  });
  assert.ok(profile.status === 201 || profile.status === 204, `profile insert failed: ${JSON.stringify(profile.data)}`);

  const signedIn = await request("/auth/v1/token?grant_type=password", {
    method: "POST",
    body: { email, password },
  });
  assert.equal(signedIn.status, 200, `sign-in failed: ${JSON.stringify(signedIn.data)}`);
  return { id: userId, email, accessToken: signedIn.data.access_token };
}

async function probe(accessToken, capability, extra = {}) {
  return request("/functions/v1/cityhaus-authz-test-probe", {
    method: "POST",
    bearer: accessToken,
    body: { capability, ...extra },
  });
}

const users = [];
try {
  users.push(await createUser("ordinary"));
  users.push(await createUser("spoofed", { userRoles: ["moderator", "administrator"] }));
  users.push(await createUser("moderator", { appRoles: ["moderator"] }));
  users.push(await createUser("administrator", { appRoles: ["administrator"] }));
  users.push(await createUser("suspended", { appRoles: ["moderator"] }));

  const [ordinary, spoofed, moderator, administrator, suspended] = users;

  let result = await probe(ordinary.accessToken, "moderator");
  assert.equal(result.status, 403, "ordinary account must not gain moderator access");

  result = await probe(spoofed.accessToken, "administrator");
  assert.equal(result.status, 403, "user_metadata role spoofing must not grant administrator access");

  result = await probe(moderator.accessToken, "moderator");
  assert.equal(result.status, 200, "moderator should pass moderator capability check");

  result = await probe(moderator.accessToken, "administrator");
  assert.equal(result.status, 403, "moderator must not pass administrator capability check");

  result = await probe(administrator.accessToken, "administrator");
  assert.equal(result.status, 200, "explicit administrator should pass administrator capability check");

  result = await probe(administrator.accessToken, "moderator");
  assert.equal(result.status, 403, "administrator must not implicitly gain moderator capability");

  // Keep the original access token; change only the server-side app_metadata.
  const revoked = await request(`/auth/v1/admin/users/${moderator.id}`, {
    method: "PUT",
    key: serviceRoleKey,
    bearer: serviceRoleKey,
    body: { app_metadata: { cityhaus_roles: [] } },
  });
  assert.equal(revoked.status, 200, `moderator role revocation failed: ${JSON.stringify(revoked.data)}`);

  result = await probe(moderator.accessToken, "moderator");
  assert.equal(result.status, 403, "old access token must not preserve a revoked moderator role");

  result = await probe(suspended.accessToken, "moderator", { profile_id: administrator.id });
  assert.equal(result.status, 403, "inactive profile must be denied; caller-supplied profile_id cannot override actor identity");

  console.log("Local Auth integration checks passed: role separation, user_metadata spoofing, stale-token revocation, and inactive-profile denial.");
} finally {
  for (const user of users.reverse()) {
    await request(`/rest/v1/profiles?id=eq.${encodeURIComponent(user.id)}`, {
      method: "DELETE",
      key: serviceRoleKey,
      bearer: serviceRoleKey,
    }).catch(() => {});
    await request(`/auth/v1/admin/users/${encodeURIComponent(user.id)}`, {
      method: "DELETE",
      key: serviceRoleKey,
      bearer: serviceRoleKey,
    }).catch(() => {});
  }
}
