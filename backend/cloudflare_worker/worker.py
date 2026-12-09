"""Cloudflare Python Worker entrypoint for Loopin's staged free-tier migration."""
import json
from workers import WorkerEntrypoint, Response
import asyncpg

from youtube_recommendations import (
    YouTubeMusicError,
    recommendations_for,
    search_tracks,
)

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

        if method == "OPTIONS":
            return self._json({}, status=204)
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
        if path == "/api/recommendations/youtube/search" and method == "POST":
            return await self._youtube_search(request)
        if path == "/api/recommendations/youtube/discover" and method == "POST":
            return await self._youtube_discover(request)
        if path == "/api/recommendations/youtube/next" and method == "POST":
            return await self._youtube_next(request)
        if path in ("/api/recommendations/youtube/mix", "/api/recommendations/youtube/repeat") and method == "POST":
            return await self._youtube_personal_radio(request, repeat=path.endswith("/repeat"))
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
            return self._json({"status": "ok", "service": "loopin-api", "database": "ok"})
        except Exception:
            return self._json(
                {"status": "degraded", "service": "loopin-api", "database": "unavailable"},
                status=503,
            )

    async def _read_json(self, request):
        try:
            body = await request.json()
        except Exception:
            return None
        return body if isinstance(body, dict) else None

    @staticmethod
    def _limit(body, default=30):
        try:
            return max(1, min(int(body.get("limit", default)), 50))
        except (TypeError, ValueError):
            return default

    async def _youtube_search(self, request):
        body = await self._read_json(request)
        if body is None:
            return self._json({"detail": "Invalid JSON body."}, status=400)
        query = str(body.get("query", "")).strip()[:120]
        if not query:
            return self._json({"detail": "A search query is required."}, status=400)
        try:
            tracks = await search_tracks(query, self._limit(body, 36))
            return self._json({"tracks": tracks, "count": len(tracks), "source": "youtube_v2"})
        except ValueError as error:
            return self._json({"detail": str(error)}, status=400)
        except YouTubeMusicError:
            return self._json({"detail": "YouTube Music is temporarily unavailable."}, status=502)
        except Exception:
            return self._json({"detail": "Recommendation provider request failed."}, status=502)

    async def _youtube_discover(self, request):
        body = await self._read_json(request)
        if body is None:
            return self._json({"detail": "Invalid JSON body."}, status=400)
        query = str(body.get("query") or "popular songs India").strip()[:120]
        try:
            tracks = await search_tracks(query, self._limit(body, 36))
            return self._json({
                "queue": tracks, "count": len(tracks), "requested": self._limit(body, 36),
                "has_more": len(tracks) >= self._limit(body, 36), "source": "youtube_v2_discover",
            })
        except YouTubeMusicError:
            return self._json({"detail": "YouTube Music is temporarily unavailable."}, status=502)
        except Exception:
            return self._json({"detail": "Recommendation provider request failed."}, status=502)

    async def _youtube_next(self, request):
        body = await self._read_json(request)
        if body is None:
            return self._json({"detail": "Invalid JSON body."}, status=400)
        current = body.get("current")
        if not isinstance(current, dict) or not str(current.get("title", "")).strip():
            return self._json({"detail": "current.title is required."}, status=400)
        try:
            queue = await recommendations_for(current, self._limit(body, 50))
            excluded = {str(current.get("id", ""))}
            raw_existing = body.get("queue", [])
            if isinstance(raw_existing, list):
                excluded.update(
                    str(item.get("id", "")) for item in raw_existing
                    if isinstance(item, dict) and item.get("id")
                )
            seen = set()
            filtered_queue = []
            for song in queue:
                song_id = str(song.get("id", ""))
                if not song_id or song_id in excluded or song_id in seen:
                    continue
                seen.add(song_id)
                filtered_queue.append(song)
            queue = filtered_queue
            return self._json({
                "queue": queue, "count": len(queue), "requested": self._limit(body, 50),
                "has_more": len(queue) >= self._limit(body, 50), "source": "youtube_v2_radio",
            })
        except ValueError as error:
            return self._json({"detail": str(error)}, status=400)
        except YouTubeMusicError:
            return self._json({"detail": "YouTube Music is temporarily unavailable."}, status=502)
        except Exception:
            return self._json({"detail": "Recommendation provider request failed."}, status=502)

    async def _youtube_personal_radio(self, request, repeat=False):
        body = await self._read_json(request)
        if body is None:
            return self._json({"detail": "Invalid JSON body."}, status=400)
        limit = self._limit(body, 25)
        connection = await self._connect()
        try:
            user_id = await authenticate_request(request, self.env, connection)
            if user_id is None:
                return self._json({"detail": "Authentication credentials were not provided or are invalid."}, status=401)
            liked = await connection.fetchrow(
                """
                SELECT song_id, title, artist, album, image_url
                FROM listening_likedsong
                WHERE user_id = $1
                ORDER BY liked_at DESC
                LIMIT 1 OFFSET $2
                """,
                user_id,
                1 if repeat else 0,
            )
            if not liked:
                tracks = await search_tracks("popular songs India", limit)
                source = "youtube_v2_discover_fallback"
            else:
                tracks = await recommendations_for({
                    "id": liked["song_id"], "title": liked["title"],
                    "artist": liked["artist"], "album": liked["album"],
                }, limit)
                source = "youtube_v2_mix" if not repeat else "youtube_v2_repeat"
            return self._json({"queue": tracks, "count": len(tracks), "source": source})
        except YouTubeMusicError:
            return self._json({"detail": "YouTube Music is temporarily unavailable."}, status=502)
        except Exception:
            return self._json({"detail": "Personalized recommendations are temporarily unavailable."}, status=502)
        finally:
            await connection.close()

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
            if not user or not user["is_active"] or not verify_django_password(password, user["password"]):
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
            user = await connection.fetchrow("SELECT id, is_active FROM auth_user WHERE id = $1", user_id)
            if not user or not user["is_active"]:
                return self._json({"detail": "User is inactive or does not exist."}, status=401)
            return self._json({"access": make_token(user_id, secret, "access", ACCESS_LIFETIME)})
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
