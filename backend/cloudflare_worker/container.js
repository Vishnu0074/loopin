import { Container } from "@cloudflare/containers";
import { env } from "cloudflare:workers";

/**
 * One named instance is used for production bootstrap and WebSocket affinity.
 * Secrets are Worker secrets, explicitly forwarded as container env vars.
 */
export class LoopinDjangoContainer extends Container {
  defaultPort = 8000;
  sleepAfter = "15m";

  envVars = {
    DJANGO_SETTINGS_MODULE: "config.settings",
    SECRET_KEY: env.DJANGO_SECRET_KEY,
    DATABASE_URL: env.DATABASE_URL,
    DEBUG: "False",
    ALLOWED_HOSTS:
      env.ALLOWED_HOSTS ??
      "localhost,127.0.0.1,.workers.dev,loopin-api.vishnusajan71.workers.dev",
    CSRF_TRUSTED_ORIGINS:
      env.CSRF_TRUSTED_ORIGINS ??
      "https://*.workers.dev,https://loopin-api.vishnusajan71.workers.dev",
    REDIS_URL: env.REDIS_URL ?? "",
    MEDIA_ROOT: "/tmp/loopin-media",
    PORT: "8000",
    ASGI_THREADS: "4",
    RUN_MIGRATIONS: "false"
  };
}
