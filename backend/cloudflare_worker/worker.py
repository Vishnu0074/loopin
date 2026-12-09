"""Cloudflare Python Worker entrypoint for the free-tier migration foundation.

This is intentionally a small, database-backed readiness surface. It does not
pretend to replace the Django API yet; feature routes must be ported and
contract-tested before the Flutter clients are switched to this Worker.
"""
import json
from workers import WorkerEntrypoint, Response
import asyncpg


class Default(WorkerEntrypoint):
    async def fetch(self, request):
        url = request.url
        path = url.split("?", 1)[0].rstrip("/")

        if path in ("", "/healthz"):
            return self._json({"status": "ok", "service": "loopin-api-worker"})

        if path == "/api/catalog/health":
            return await self._database_health()

        return self._json(
            {"detail": "Not found."},
            status=404,
        )

    async def _database_health(self):
        try:
            # Hyperdrive supplies a pooled Neon connection string. Do not read
            # DATABASE_URL from source code or expose connection details.
            connection = await asyncpg.connect(
                self.env.HYPERDRIVE.connection_string,
                timeout=3,
            )
            try:
                await connection.fetchval("SELECT 1")
            finally:
                await connection.close()
            return self._json(
                {"status": "ok", "service": "loopin-api", "database": "ok"}
            )
        except Exception:
            # Keep credentials, hostnames and provider errors out of responses.
            return self._json(
                {"status": "degraded", "service": "loopin-api", "database": "unavailable"},
                status=503,
            )

    @staticmethod
    def _json(payload, status=200):
        return Response(
            json.dumps(payload),
            status=status,
            headers={"content-type": "application/json; charset=utf-8"},
        )
