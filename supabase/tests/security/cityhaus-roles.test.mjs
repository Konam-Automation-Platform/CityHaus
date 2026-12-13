import test from "node:test";
import assert from "node:assert/strict";
import {
  cityHausRolesFromAppMetadata,
  hasCityHausRole,
} from "../../functions/_shared/cityhaus-roles.mjs";

test("recognizes an explicitly assigned moderator role", () => {
  assert.equal(hasCityHausRole({ cityhaus_roles: ["moderator"] }, "moderator"), true);
  assert.equal(hasCityHausRole({ cityhaus_roles: ["moderator"] }, "administrator"), false);
});

test("recognizes administrator only when explicitly assigned", () => {
  assert.equal(hasCityHausRole({ cityhaus_roles: ["administrator"] }, "administrator"), true);
  assert.equal(hasCityHausRole({ cityhaus_roles: ["moderator"] }, "administrator"), false);
});

test("does not treat user_metadata-shaped values as app_metadata roles", () => {
  const userMetadata = { cityhaus_roles: ["administrator"] };
  assert.deepEqual(cityHausRolesFromAppMetadata(userMetadata), ["administrator"]);
  // The request handler contract supplies user.app_metadata only. A complete
  // user object or user_metadata object is not an app_metadata value.
  const completeUser = {
    app_metadata: {},
    user_metadata: { cityhaus_roles: ["administrator"] },
  };
  assert.equal(hasCityHausRole(completeUser, "administrator"), false);
});

test("fails closed for missing, null and malformed app_metadata", () => {
  for (const value of [undefined, null, "moderator", 7, [], {}]) {
    assert.deepEqual(cityHausRolesFromAppMetadata(value), []);
  }
  assert.deepEqual(cityHausRolesFromAppMetadata({ cityhaus_roles: "administrator" }), []);
  assert.deepEqual(cityHausRolesFromAppMetadata({ cityhaus_roles: null }), []);
});

test("ignores unknown roles and non-string values", () => {
  assert.deepEqual(
    cityHausRolesFromAppMetadata({
      cityhaus_roles: ["moderator", "superuser", 42, null, "administrator"],
    }),
    ["administrator", "moderator"],
  );
  assert.equal(hasCityHausRole({ cityhaus_roles: ["superuser"] }, "administrator"), false);
});

test("does not grant roles from inherited properties", () => {
  const metadata = Object.create({ cityhaus_roles: ["administrator"] });
  assert.deepEqual(cityHausRolesFromAppMetadata(metadata), []);
});

test("rejects unknown requested role names", () => {
  const metadata = { cityhaus_roles: ["administrator", "moderator"] };
  assert.equal(hasCityHausRole(metadata, "superuser"), false);
  assert.equal(hasCityHausRole(metadata, ""), false);
});
