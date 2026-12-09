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
      return new Response(JSON.stringify({
        status: "healthy",
        service: "loopin-django-staging-edge",
        container: "not_checked"
      }), { headers: JSON_HEADERS });
    }
    if (!env.DATABASE_URL || !env.DJANGO_SECRET_KEY) {
      return new Response(JSON.stringify({
        error: "Staging backend configuration is incomplete"
      }), { status: 503, headers: JSON_HEADERS });
    }
    try {
      const django = env.LOOPIN_DJANGO.getByName("loopin-django-staging");
      return await django.fetch(request);
    } catch (error) {
      console.error("Loopin staging container request failed", {
        name: error?.name ?? "Error"
      });
      return new Response(JSON.stringify({
        error: "Staging backend temporarily unavailable",
        service: "loopin-django-staging"
      }), { status: 502, headers: JSON_HEADERS });
    }
  }
};
