import { withDatabase } from "./db.js";
import {
  getUserPayload,
  readBearerUserId,
  signSimpleJwt,
  TOKEN_LIFETIMES,
  verifyDjangoPassword,
  verifySimpleJwt,
} from "./auth.js";

export interface Env {
  HYPERDRIVE?: { connectionString: string };
  SECRET_KEY?: string;
}

const JSON_HEADERS = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "x-content-type-options": "nosniff",
  "referrer-policy": "no-referrer",
};

const API_PREFIXES = [
  "/api/auth/",
  "/api/catalog/",
  "/api/listening/",
  "/api/recommendations/",
  "/api/playlists/",
  "/api/listen-together/",
];

function json(payload: unknown, status = 200, requestId?: string): Response {
  const headers = new Headers(JSON_HEADERS);
  if (requestId) headers.set("x-request-id", requestId);
  return new Response(JSON.stringify(payload), { status, headers });
}

function getRequestId(request: Request): string {
  const supplied = request.headers.get("x-request-id")?.trim();
  if (supplied && /^[a-zA-Z0-9._-]{1,100}$/.test(supplied)) return supplied;
  return crypto.randomUUID();
}

function cors(request: Request, response: Response): Response {
  const headers = new Headers(response.headers);
  headers.set("access-control-allow-origin", "*");
  headers.set("access-control-allow-methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS");
  headers.set("access-control-allow-headers", "Authorization, Content-Type, X-Request-ID");
  headers.set("access-control-max-age", "86400");
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

function isKnownApiPrefix(pathname: string): boolean {
  return API_PREFIXES.some((prefix) => pathname.startsWith(prefix));
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const raw = await request.arrayBuffer();
    if (raw.byteLength > 16_384) return null;
    const value: unknown = JSON.parse(new TextDecoder().decode(raw));
    return value && typeof value === "object" && !Array.isArray(value)
      ? value as Record<string, unknown>
      : null;
  } catch {
    return null;
  }
}

function authUnavailable(env: Env): Response | null {
  if (!env.SECRET_KEY) return json({ detail: "Authentication is not configured." }, 503);
  if (!env.HYPERDRIVE?.connectionString) return json({ detail: "Database is not configured." }, 503);
  return null;
}

async function databaseHealth(env: Env): Promise<Response> {
  try {
    const started = Date.now();
    await withDatabase(env, async (client) => {
      const result = await client.query("SELECT 1 AS ok");
      if (Number(result.rows[0]?.ok) !== 1) throw new Error("Unexpected database health result");
    });
    return json({
      status: "ok",
      service: "loopin-api-native-staging",
      database: "connected",
      provider: "neon",
      connection: "cloudflare-hyperdrive",
      latency_ms: Date.now() - started,
    });
  } catch (error) {
    console.error("Native Worker database health check failed", {
      name: error?.name ?? "Error",
      code: error?.code ?? "unknown",
    });
    return json({ status: "degraded", database: "unavailable" }, 503);
  }
}

async function login(request: Request, env: Env): Promise<Response> {
  const unavailable = authUnavailable(env);
  if (unavailable) return unavailable;
  const body = await readJson(request);
  if (!body) return json({ detail: "Invalid JSON body." }, 400);

  const identifier = String(body.email ?? body.username ?? "").trim().toLowerCase();
  const password = String(body.password ?? "");
  if (!identifier || !password) return json({ detail: "Email and password are required." }, 400);

  try {
    return await withDatabase(env, async (client) => {
      const result = await client.query(
        `SELECT id, password, is_active
           FROM auth_user
          WHERE lower(email) = $1 OR lower(username) = $1
          ORDER BY CASE WHEN lower(email) = $1 THEN 0 ELSE 1 END
          LIMIT 1`,
        [identifier],
      );
      const user = result.rows[0];
      if (!user || !user.is_active || !(await verifyDjangoPassword(password, user.password))) {
        return json({ detail: "Invalid email or password." }, 401);
      }
      const profile = await getUserPayload(client, user.id);
      if (!profile) return json({ detail: "User not found." }, 404);
      const [access, refresh] = await Promise.all([
        signSimpleJwt(user.id, env.SECRET_KEY!, "access", TOKEN_LIFETIMES.access),
        signSimpleJwt(user.id, env.SECRET_KEY!, "refresh", TOKEN_LIFETIMES.refresh),
      ]);
      return json({ user: profile, access, refresh });
    });
  } catch (error) {
    console.error("Native Worker login failed", {
      name: error?.name ?? "Error",
      code: error?.code ?? "unknown",
    });
    return json({ detail: "Authentication is temporarily unavailable." }, 503);
  }
}

async function me(request: Request, env: Env): Promise<Response> {
  if (!env.SECRET_KEY || !env.HYPERDRIVE?.connectionString) {
    return json({ detail: "Authentication is not configured." }, 503);
  }
  try {
    return await withDatabase(env, async (client) => {
      const userId = await readBearerUserId(request, env, client);
      if (!userId) {
        return json({ detail: "Authentication credentials were not provided or are invalid." }, 401);
      }
      const profile = await getUserPayload(client, userId);
      return profile ? json(profile) : json({ detail: "User not found." }, 404);
    });
  } catch (error) {
    console.error("Native Worker profile lookup failed", {
      name: error?.name ?? "Error",
      code: error?.code ?? "unknown",
    });
    return json({ detail: "Profile is temporarily unavailable." }, 503);
  }
}

async function refresh(request: Request, env: Env): Promise<Response> {
  const unavailable = authUnavailable(env);
  if (unavailable) return unavailable;
  const body = await readJson(request);
  if (!body) return json({ detail: "Invalid JSON body." }, 400);
  const claims = await verifySimpleJwt(String(body.refresh ?? ""), env.SECRET_KEY!, "refresh");
  if (!claims) return json({ detail: "Token is invalid or expired." }, 401);

  try {
    return await withDatabase(env, async (client) => {
      const result = await client.query(
        "SELECT id FROM auth_user WHERE id = $1 AND is_active = TRUE LIMIT 1",
        [claims.user_id],
      );
      if (!result.rows[0]) return json({ detail: "User is inactive or does not exist." }, 401);
      const access = await signSimpleJwt(
        result.rows[0].id,
        env.SECRET_KEY!,
        "access",
        TOKEN_LIFETIMES.access,
      );
      return json({ access });
    });
  } catch (error) {
    console.error("Native Worker token refresh failed", {
      name: error?.name ?? "Error",
      code: error?.code ?? "unknown",
    });
    return json({ detail: "Token refresh is temporarily unavailable." }, 503);
  }
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const id = getRequestId(request);
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/$/, "") || "/";
    const method = request.method.toUpperCase();

    let response: Response;
    if (method === "OPTIONS") {
      response = new Response(null, { status: 204, headers: JSON_HEADERS });
    } else if (method === "GET" && ["/_native/health", "/healthz"].includes(path)) {
      response = json({
        status: "ok",
        service: "loopin-api-native-staging",
        runtime: "cloudflare-workers",
        database: "not_checked",
        request_id: id,
      }, 200, id);
    } else if (method === "GET" && path === "/api/catalog/health") {
      response = await databaseHealth(env);
    } else if (method === "POST" && ["/api/auth/login", "/api/auth/token"].includes(path)) {
      response = await login(request, env);
    } else if (method === "GET" && path === "/api/auth/me") {
      response = await me(request, env);
    } else if (method === "POST" && path === "/api/auth/token/refresh") {
      response = await refresh(request, env);
    } else if (isKnownApiPrefix(url.pathname)) {
      response = json({
        detail: "This endpoint has not been migrated to the native Worker yet.",
        code: "migration_incomplete",
        request_id: id,
      }, 501, id);
    } else {
      response = json({ detail: "Not found.", request_id: id }, 404, id);
    }

    return cors(request, response);
  },
};
