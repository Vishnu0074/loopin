"""Cloudflare Python Worker entrypoint for Loopin's staged free-tier migration."""
import json
from workers import WorkerEntrypoint, Response
import asyncpg

from auth import (
    authenticate_request,
    make_token,
    user_payload,
    verify_django_password,
    verify_token,
)

ACCESS_LIFETIME = 30 * 24 * 60 * 60
REFRESH_LIFETIME = 30 * 24 * 60 * 60


class Default(WorkerEntrypoint):
    async def fetch(self, request):
        path = request.url.split("?", 1)[0].rstrip("/")
        method = request.method.upper()

        if path in ("", "/healthz") and method == "GET":
            return self._json({"status": "ok", "service": "loopin-api-worker"})

        if path == "/api/catalog/health" and method == "GET":
            return await self._database_health()

        if path in ("/api/auth/login", "/api/auth/token") and method == "POST":
            return await self._login(request)

        if path == "/api/auth/me" and method == "GET":
            return await self._me(request)

        if path == "/api/auth/token/refresh" and method == "POST":
            return await self._refresh(request)

        return self._json({"detail": "Not found."}, status=404)

    async def _connect(self):
        return await asyncpg.connect(
            self.env.HYPERDRIVE.connection_string,
            timeout=5,
            command_timeout=10,
        )

    async def _database_health(self):
        try:
            connection = await self._connect()
            try:
                await connection.fetchval("SELECT 1")
            finally:
                await connection.close()
            return self._json(
                {"status": "ok", "service": "loopin-api", "database": "ok"}
            )
        except Exception:
            return self._json(
                {"status": "degraded", "service": "loopin-api", "database": "unavailable"},
                status=503,
            )

    async def _login(self, request):
        try:
            body = await request.json()
        except Exception:
            return self._json({"detail": "Invalid JSON body."}, status=400)
        identifier = str(body.get("email", body.get("username", ""))).strip().lower()
        password = str(body.get("password", ""))
        if not identifier or not password:
            return self._json({"detail": "Email and password are required."}, status=400)

        connection = await self._connect()
        try:
            user = await connection.fetchrow(
                """
                SELECT id, username, password, is_active
                FROM auth_user
                WHERE lower(email) = $1 OR lower(username) = $1
                ORDER BY CASE WHEN lower(email) = $1 THEN 0 ELSE 1 END
                LIMIT 1
                """,
                identifier,
            )
            if (
                not user
                or not user["is_active"]
                or not verify_django_password(password, user["password"])
            ):
                return self._json({"detail": "Invalid email or password."}, status=401)

            secret = getattr(self.env, "SECRET_KEY", None)
            if not secret:
                return self._json({"detail": "Authentication is not configured."}, status=503)

            access = make_token(user["id"], secret, "access", ACCESS_LIFETIME)
            refresh = make_token(user["id"], secret, "refresh", REFRESH_LIFETIME)
            profile = await user_payload(connection, user["id"])
            return self._json({"user": profile, "access": access, "refresh": refresh})
        finally:
            await connection.close()

    async def _me(self, request):
        connection = await self._connect()
        try:
            user_id = await authenticate_request(request, self.env, connection)
            if user_id is None:
                return self._json({"detail": "Authentication credentials were not provided or are invalid."}, status=401)
            profile = await user_payload(connection, user_id)
            if profile is None:
                return self._json({"detail": "User not found."}, status=404)
            return self._json(profile)
        finally:
            await connection.close()

    async def _refresh(self, request):
        try:
            body = await request.json()
        except Exception:
            return self._json({"detail": "Invalid JSON body."}, status=400)
        secret = getattr(self.env, "SECRET_KEY", None)
        if not secret:
            return self._json({"detail": "Authentication is not configured."}, status=503)
        claims = verify_token(str(body.get("refresh", "")), secret, "refresh")
        if not claims:
            return self._json({"detail": "Token is invalid or expired."}, status=401)
        try:
            user_id = int(claims["user_id"])
        except (KeyError, TypeError, ValueError):
            return self._json({"detail": "Token is invalid or expired."}, status=401)

        connection = await self._connect()
        try:
            user = await connection.fetchrow(
                "SELECT id, is_active FROM auth_user WHERE id = $1", user_id
            )
            if not user or not user["is_active"]:
                return self._json({"detail": "User is inactive or does not exist."}, status=401)
            access = make_token(user_id, secret, "access", ACCESS_LIFETIME)
            return self._json({"access": access})
        finally:
            await connection.close()

    @staticmethod
    def _json(payload, status=200):
        return Response(
            json.dumps(payload, default=str),
            status=status,
            headers={
                "content-type": "application/json; charset=utf-8",
                "access-control-allow-origin": "*",
                "access-control-allow-headers": "Authorization, Content-Type",
                "access-control-allow-methods": "GET, POST, PATCH, OPTIONS",
            },
        )
