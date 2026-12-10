export interface Env {
  // Added in the database integration slice after the existing Hyperdrive
  // binding ID is verified. Never put database credentials in source control.
  HYPERDRIVE?: HyperdriveBinding;
  SECRET_KEY?: string;
}

interface HyperdriveBinding {
  connectionString: string;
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

function requestId(request: Request): string {
  const supplied = request.headers.get("x-request-id")?.trim();
  if (supplied && /^[a-zA-Z0-9._-]{1,100}$/.test(supplied)) return supplied;
  return crypto.randomUUID();
}

function cors(request: Request, response: Response): Response {
  const headers = new Headers(response.headers);
  const origin = request.headers.get("origin");
  // Preserve the current API's permissive origin policy for this isolated
  // staging entrypoint. Tighten this only after all client origins are known.
  if (origin) headers.set("access-control-allow-origin", origin);
  headers.set("vary", "Origin");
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

export default {
  async fetch(request: Request, _env: Env): Promise<Response> {
    const id = requestId(request);
    const url = new URL(request.url);
    const method = request.method.toUpperCase();

    let response: Response;

    if (method === "OPTIONS") {
      response = new Response(null, { status: 204, headers: JSON_HEADERS });
    } else if (method === "GET" && ["/_native/health", "/healthz"].includes(url.pathname)) {
      response = json({
        status: "ok",
        service: "loopin-api-native-staging",
        runtime: "cloudflare-workers",
        database: "not_connected",
        request_id: id,
      }, 200, id);
    } else if (isKnownApiPrefix(url.pathname)) {
      // Do not pretend an unimplemented Django endpoint is available. This
      // explicit response is useful during staging and prevents accidental
      // client cutover to a partial implementation.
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
