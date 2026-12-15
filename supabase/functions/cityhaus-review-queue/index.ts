import { createClient } from "npm:@supabase/supabase-js@2.120.0";
import { authorizeCityHausStaff } from "../_shared/authorize-cityhaus-staff.mjs";

type StaffRole = "moderator" | "administrator";
type CaseType = "property" | "verification" | "report";

const requiredEnv = (name: string): string => {
  const value = Deno.env.get(name);
  if (!value) throw new Error("Missing server environment configuration");
  return value;
};

const supabaseUrl = requiredEnv("SUPABASE_URL");
const anonKey = requiredEnv("SUPABASE_ANON_KEY");
const serviceRoleKey = requiredEnv("SUPABASE_SERVICE_ROLE_KEY");

const authClient = createClient(supabaseUrl, anonKey, {
  auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
});
const serviceClient = createClient(supabaseUrl, serviceRoleKey, {
  auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false },
});

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

const respond = (body: unknown, status = 200): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json; charset=utf-8" },
  });

const isCaseType = (value: unknown): value is CaseType =>
  value === "property" || value === "verification" || value === "report";

const isUuid = (value: unknown): value is string =>
  typeof value === "string" &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);

async function listSharedQueue(): Promise<Response> {
  const [properties, verifications, reports] = await Promise.all([
    serviceClient
      .from("properties")
      .select("id,title,property_type,moderation_status,submitted_at,assigned_to_profile_id,assigned_at")
      .eq("moderation_status", "submitted")
      .order("submitted_at", { ascending: true })
      .limit(100),
    serviceClient
      .from("verification_records")
      .select("id,verification_type,status,submitted_at,assigned_to_profile_id,assigned_at")
      .in("status", ["pending", "action_required"])
      .order("submitted_at", { ascending: true })
      .limit(100),
    serviceClient
      .from("reports")
      .select("id,reason_code,status,created_at,assigned_to_profile_id,assigned_at")
      .in("status", ["new", "under_review", "action_required"])
      .order("created_at", { ascending: true })
      .limit(100),
  ]);

  if (properties.error || verifications.error || reports.error) {
    console.error("CityHaus shared queue query failed", {
      properties: properties.error?.message,
      verifications: verifications.error?.message,
      reports: reports.error?.message,
    });
    return respond({ error: "queue_unavailable" }, 500);
  }

  const cases = [
    ...(properties.data ?? []).map((row) => ({
      caseType: "property",
      caseId: row.id,
      title: row.title,
      propertyType: row.property_type,
      status: row.moderation_status,
      submittedAt: row.submitted_at,
      claimed: row.assigned_to_profile_id !== null,
      assignedAt: row.assigned_at,
    })),
    ...(verifications.data ?? []).map((row) => ({
      caseType: "verification",
      caseId: row.id,
      verificationType: row.verification_type,
      status: row.status,
      submittedAt: row.submitted_at,
      claimed: row.assigned_to_profile_id !== null,
      assignedAt: row.assigned_at,
    })),
    ...(reports.data ?? []).map((row) => ({
      caseType: "report",
      caseId: row.id,
      reasonCode: row.reason_code,
      status: row.status,
      submittedAt: row.created_at,
      claimed: row.assigned_to_profile_id !== null,
      assignedAt: row.assigned_at,
    })),
  ];

  return respond({ cases });
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "GET" && request.method !== "POST") {
    return respond({ error: "method_not_allowed" }, 405);
  }

  const bearer = request.headers.get("Authorization")?.match(/^Bearer\s+(.+)$/i);
  const accessToken = bearer?.[1]?.trim();
  if (!accessToken) return respond({ error: "authentication_required" }, 401);

  let action: string | null = null;
  let caseType: CaseType | null = null;
  let caseId: string | null = null;
  let reason: string | null = null;

  if (request.method === "POST") {
    let body: Record<string, unknown>;
    try {
      const parsed: unknown = await request.json();
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        return respond({ error: "invalid_request" }, 400);
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return respond({ error: "invalid_request" }, 400);
    }

    const allowedKeys = new Set(["action", "caseType", "caseId", "reason"]);
    if (Object.keys(body).some((key) => !allowedKeys.has(key))) {
      return respond({ error: "invalid_request" }, 400);
    }
    if (
      typeof body.action !== "string" ||
      !["claim", "release", "force_release"].includes(body.action) ||
      !isCaseType(body.caseType) ||
      !isUuid(body.caseId)
    ) {
      return respond({ error: "invalid_request" }, 400);
    }
    action = body.action;
    caseType = body.caseType;
    caseId = body.caseId;
    if (action === "force_release") {
      if (typeof body.reason !== "string" || body.reason.trim().length === 0 || body.reason.trim().length > 1000) {
        return respond({ error: "recovery_reason_required" }, 400);
      }
      reason = body.reason.trim();
    } else if (body.reason !== undefined) {
      return respond({ error: "invalid_request" }, 400);
    }
  }

  const requiredRole: StaffRole =
    action === "force_release" ? "administrator" : "moderator";
  const authorization = await authorizeCityHausStaff({
    authClient,
    accessToken,
    requiredRole,
    profileClient: serviceClient,
  });
  if (!authorization.ok) {
    const status = authorization.reason === "role_required" ? 403 : 401;
    return respond({ error: "staff_authorization_required" }, status);
  }

  if (request.method === "GET") return await listSharedQueue();

  let rpcName: string;
  let rpcArgs: Record<string, unknown>;
  if (action === "claim") {
    rpcName = "cityhaus_claim_review_case";
    rpcArgs = {
      p_case_type: caseType,
      p_case_id: caseId,
      p_actor_profile_id: authorization.actorProfileId,
    };
  } else if (action === "release") {
    rpcName = "cityhaus_release_review_case";
    rpcArgs = {
      p_case_type: caseType,
      p_case_id: caseId,
      p_actor_profile_id: authorization.actorProfileId,
    };
  } else {
    rpcName = "cityhaus_admin_force_release_review_case";
    rpcArgs = {
      p_case_type: caseType,
      p_case_id: caseId,
      p_actor_profile_id: authorization.actorProfileId,
      p_reason: reason,
    };
  }

  const result = await serviceClient.rpc(rpcName, rpcArgs);
  if (result.error) return respond({ error: "review_operation_failed" }, 500);
  if (result.data !== true) return respond({ error: "case_unavailable_or_claim_mismatch" }, 409);
  return respond({ success: true, action });
});
