import test from "node:test";
import assert from "node:assert/strict";
import {
  cityHausRolesFromAuthUser,
  hasCityHausRole,
} from "../../functions/_shared/cityhaus-roles.mjs";

test("recognizes an explicitly assigned moderator role", () => {
  const user = { app_metadata: { cityhaus_roles: ["moderator"] } };
  assert.equal(hasCityHausRole(user, "moderator"), true);
  assert.equal(hasCityHausRole(user, "administrator"), false);
});

test("recognizes administrator only when explicitly assigned", () => {
  const user = { app_metadata: { cityhaus_roles: ["administrator"] } };
  assert.equal(hasCityHausRole(user, "administrator"), true);
  assert.equal(hasCityHausRole({ app_metadata: { cityhaus_roles: ["moderator"] } }, "administrator"), false);
});

test("never reads staff roles from user_metadata", () => {
  const user = {
    app_metadata: {},
    user_metadata: { cityhaus_roles: ["administrator", "moderator"] },
  };
  assert.deepEqual(cityHausRolesFromAuthUser(user), []);
  assert.equal(hasCityHausRole(user, "administrator"), false);
  assert.equal(hasCityHausRole(user, "moderator"), false);
});

test("fails closed for missing, null and malformed Auth user/app metadata", () => {
  for (const value of [undefined, null, "user", 7, [], {}]) {
    assert.deepEqual(cityHausRolesFromAuthUser(value), []);
  }
  for (const appMetadata of [undefined, null, "metadata", 7, [], {}]) {
    assert.deepEqual(cityHausRolesFromAuthUser({ app_metadata: appMetadata }), []);
  }
  assert.deepEqual(cityHausRolesFromAuthUser({ app_metadata: { cityhaus_roles: "administrator" } }), []);
  assert.deepEqual(cityHausRolesFromAuthUser({ app_metadata: { cityhaus_roles: null } }), []);
});

test("ignores unknown roles and non-string values", () => {
  const user = {
    app_metadata: {
      cityhaus_roles: ["moderator", "superuser", 42, null, "administrator"],
    },
  };
  assert.deepEqual(cityHausRolesFromAuthUser(user), ["administrator", "moderator"]);
  assert.equal(hasCityHausRole({ app_metadata: { cityhaus_roles: ["superuser"] } }, "administrator"), false);
});

test("does not grant roles from inherited user or metadata properties", () => {
  const inheritedMetadata = Object.create({ cityhaus_roles: ["administrator"] });
  const user = Object.create({
    app_metadata: { cityhaus_roles: ["administrator"] },
  });
  assert.deepEqual(cityHausRolesFromAuthUser(user), []);
  assert.deepEqual(cityHausRolesFromAuthUser({ app_metadata: inheritedMetadata }), []);
});

test("rejects unknown requested role names", () => {
  const user = { app_metadata: { cityhaus_roles: ["administrator", "moderator"] } };
  assert.equal(hasCityHausRole(user, "superuser"), false);
  assert.equal(hasCityHausRole(user, ""), false);
});
