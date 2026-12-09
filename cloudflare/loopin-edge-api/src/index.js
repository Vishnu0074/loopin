import { Client } from "pg";

const JSON_HEADERS = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "x-content-type-options": "nosniff",
};

function json(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...JSON_HEADERS, ...extraHeaders },
  });
}

function constantTimeEqual(left, right) {
  const encoder = new TextEncoder();
  const a = encoder.encode(left);
  const b = encoder.encode(right);

  if (a.length !== b.length) return false;

  let mismatch = 0;
  for (let i = 0; i < a.length; i += 1) {
    mismatch |= a[i] ^ b[i];
  }
  return mismatch === 0;
}

function isAuthorized(request, expectedToken) {
  if (!expectedToken) return false;

  const authorization = request.headers.get("authorization") ?? "";
  const prefix = "Bearer ";
  if (!authorization.startsWith(prefix)) return false;

  return constantTimeEqual(authorization.slice(prefix.length), expectedToken);
}

async function checkDatabase(env) {
  if (!env.HYPERDRIVE?.connectionString) {
    return json(
      {
        status: "unavailable",
        database: "not_configured",
        message: "The Hyperdrive binding is missing.",
      },
      503,
    );
  }

  const client = new Client({
    connectionString: env.HYPERDRIVE.connectionString,
    connectionTimeoutMillis: 5_000,
    query_timeout: 5_000,
    statement_timeout: 5_000,
  });

  const startedAt = Date.now();

  try {
    await client.connect();
    const result = await client.query("SELECT 1 AS ok");

    if (Number(result.rows[0]?.ok) !== 1) {
      throw new Error("Unexpected database health-check result");
    }

    return json({
      status: "healthy",
      database: "connected",
      provider: "neon",
      connection: "cloudflare-hyperdrive",
      latency_ms: Date.now() - startedAt,
    });
  } catch (error) {
    // Keep detailed errors in Cloudflare logs, but never return connection
    // strings, hostnames, SQL details, or credentials to the caller.
    console.error("Loopin database health check failed", {
      name: error?.name ?? "Error",
      code: error?.code ?? "unknown",
    });

    return json(
      {
        status: "unhealthy",
        database: "disconnected",
        message: "Database connectivity check failed.",
      },
      503,
    );
  } finally {
    try {
      await client.end();
    } catch (error) {
      console.error("Failed to close PostgreSQL client", {
        name: error?.name ?? "Error",
      });
    }
  }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method !== "GET") {
      return json(
        { error: "Method not allowed" },
        405,
        { allow: "GET" },
      );
    }

    if (url.pathname === "/" || url.pathname === "/api/info") {
      return json({
        application: "Loopin",
        service: "loopin-edge-api",
        api_version: "v1",
        status: "operational",
        database: "not_checked",
      });
    }

    if (url.pathname === "/health") {
      return json({
        status: "healthy",
        service: "loopin-edge-api",
        timestamp: new Date().toISOString(),
      });
    }

    if (url.pathname === "/health/database") {
      if (!isAuthorized(request, env.HEALTH_CHECK_TOKEN)) {
        return json({ error: "Unauthorized" }, 401, {
          "www-authenticate": "Bearer",
        });
      }

      return checkDatabase(env);
    }

    return json({ error: "Not found" }, 404);
  },
};
