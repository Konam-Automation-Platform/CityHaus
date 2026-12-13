// LOCAL-ONLY integration-test fixture. Never deploy this function.
// It exposes no CityHaus business operation; it proves fresh Auth role checks
// and active-profile gating against the disposable local Supabase stack.
import { createClient } from "npm:@supabase/supabase-js@2";
import { authorizeCityHausStaffRequest } from "../_shared/cityhaus-staff-authorization.ts";

const corsHeaders = {
  "Content-Type": "application/json",
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

Deno.serve(async (request: Request) => {
  if (request.method !== "POST") {
    return json(405, { error: "method_not_allowed" });
  }

  const authorization = request.headers.get("Authorization") ?? "";
  const match = authorization.match(/^Bearer\s+(.+)$/i);
  if (!match) return json(401, { error: "missing_bearer_token" });

  let body: { capability?: unknown };
  try {
    body = await request.json();
  } catch {
    return json(400, { error: "invalid_json" });
  }

  const requiredRole = body?.capability;
  if (requiredRole !== "moderator" && requiredRole !== "administrator") {
    return json(400, { error: "unsupported_test_capability" });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json(503, { error: "local_test_environment_incomplete" });
  }

  const authClient = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const profileClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const result = await authorizeCityHausStaffRequest({
    accessToken: match[1],
    requiredRole,
    getUser: (token) => authClient.auth.getUser(token),
    getProfileStatus: async (profileId) => {
      const { data, error } = await profileClient
        .from("profiles")
        .select("account_status")
        .eq("id", profileId)
        .maybeSingle();
      return { status: data?.account_status ?? null, error };
    },
  });

  if (!result.authorized) {
    return json(result.status, { error: result.reason });
  }

  // The only successful result is a boolean capability probe. No table data,
  // user metadata, role list, profile fields or caller-supplied IDs are returned.
  return json(200, { authorized: true, capability: requiredRole });
});
