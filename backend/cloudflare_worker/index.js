import { LoopinDjangoContainer } from "./container.js";

export { LoopinDjangoContainer };

const JSON_HEADERS = {
  "content-type": "application/json; charset=utf-8",
  "cache-control": "no-store",
  "x-content-type-options": "nosniff"
};

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/_cloudflare/health") {
      return new Response(
        JSON.stringify({
          status: "healthy",
          service: "loopin-django-production-edge",
          container: "not_checked"
        }),
        { headers: JSON_HEADERS }
      );
    }

    // Fail closed: never allow Django to silently fall back to its local
    // SQLite database or the development SECRET_KEY when staging secrets
    // have not been configured.
    if (!env.DATABASE_URL || !env.DJANGO_SECRET_KEY) {
      return new Response(
        JSON.stringify({ error: "Backend configuration is incomplete" }),
        { status: 503, headers: JSON_HEADERS }
      );
    }

    // A stable Durable Object name gives staging one Django process and
    // preserves WebSocket affinity during initial compatibility testing.
    try {
      const django = env.LOOPIN_DJANGO.getByName("loopin-django-production");
      return await django.fetch(request);
    } catch (error) {
      console.error("Loopin production container request failed", {
        name: error?.name ?? "Error"
      });

      return new Response(
        JSON.stringify({
          error: "Staging backend temporarily unavailable",
          service: "loopin-django-production"
        }),
        { status: 502, headers: JSON_HEADERS }
      );
    }
  }
};
