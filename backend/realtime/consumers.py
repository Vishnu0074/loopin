import json
from urllib.parse import parse_qs

from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.db import database_sync_to_async
from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import AuthenticationFailed


PLAYER_STATES = {}
PLAYER_CLIENTS = {}
PLAYER_OWNERS = {}


class PlayerConsumer(AsyncJsonWebsocketConsumer):
    """Per-user realtime bus with one authoritative audio player per account."""

    async def connect(self):
        self.user = await self._authenticate()
        if self.user is None:
            await self.close(code=4401)
            return

        query = parse_qs(self.scope.get("query_string", b"").decode())
        self.client_id = (query.get("client_id") or [self.channel_name])[0]
        self.client_role = (query.get("role") or ["controller"])[0]
        self.is_player = self.client_role == "player"
        self.group_name = f"player_{self.user.pk}"

        await self.channel_layer.group_add(self.group_name, self.channel_name)
        self.state = PLAYER_STATES.setdefault(self.user.pk, {
            "type": "player_state", "track": None, "position_ms": 0,
            "duration_ms": 0, "playing": False, "queue": [], "lyrics": None,
            "revision": 0,
        })

        if self.is_player:
            clients = PLAYER_CLIENTS.setdefault(self.user.pk, {})
            clients[self.client_id] = self.channel_name
            current_owner = PLAYER_OWNERS.get(self.user.pk)
            # Recover cleanly if the previous owner disappeared without a
            # graceful WebSocket disconnect (for example, a process restart).
            if current_owner not in clients:
                PLAYER_OWNERS[self.user.pk] = self.client_id

        await self.accept()
        # Send ownership directly before the initial snapshot so the newly
        # connected player cannot briefly act as a second queue generator.
        await self._send_owner_status()
        await self._broadcast_owner_status(exclude_channel=self.channel_name)
        await self.send_json(self.state)

    async def disconnect(self, close_code):
        if not hasattr(self, "group_name"):
            return
        await self.channel_layer.group_discard(self.group_name, self.channel_name)
        if self.is_player:
            clients = PLAYER_CLIENTS.get(self.user.pk, {})
            if clients.get(self.client_id) == self.channel_name:
                clients.pop(self.client_id, None)
            if not clients:
                PLAYER_CLIENTS.pop(self.user.pk, None)
            if PLAYER_OWNERS.get(self.user.pk) == self.client_id:
                next_owner = next(iter(clients), None)
                if next_owner:
                    PLAYER_OWNERS[self.user.pk] = next_owner
                else:
                    PLAYER_OWNERS.pop(self.user.pk, None)
                await self._broadcast_owner_status()

    async def _send_owner_status(self):
        await self.send_json({
            "type": "playback_owner",
            "owner_id": PLAYER_OWNERS.get(self.user.pk),
            "is_owner": PLAYER_OWNERS.get(self.user.pk) == self.client_id,
        })

    async def _broadcast_owner_status(self, exclude_channel=None):
        owner_id = PLAYER_OWNERS.get(self.user.pk)
        await self.channel_layer.group_send(
            self.group_name,
            {"type": "player.event", "payload": {
                "type": "playback_owner",
                "owner_id": owner_id,
                "exclude_channel": exclude_channel,
            }},
        )

    async def receive_json(self, content, **kwargs):
        action = content.get("action")
        if action == "subscribe":
            await self._send_owner_status()
            self.state = PLAYER_STATES.get(self.user.pk, self.state)
            await self.send_json(self.state)
        elif action == "state":
            if self._is_owner():
                await self._broadcast_state(content.get("state") or {})
        elif action == "lyrics":
            if self._is_owner():
                await self._broadcast_lyrics(content)
        elif action == "queue":
            if self._is_owner():
                await self._broadcast_queue(content.get("queue") or [])
        elif action == "playback_event":
            if self._is_owner():
                await self._broadcast_playback_event(content)
        elif action in {"next", "previous", "play", "pause", "toggle", "seek"}:
            await self._send_command_to_owner(action, content)
        elif action == "append_track":
            track = content.get("track")
            if isinstance(track, dict) and track.get("id"):
                await self._send_command_to_owner("append_track", {
                    "track": track, "request_id": content.get("request_id"),
                })
            else:
                await self.send_json({"type": "error", "request_id": content.get("request_id"), "message": "A valid track is required."})
        elif action == "play_track":
            track = content.get("track")
            if isinstance(track, dict) and track.get("id"):
                await self._send_command_to_owner("play_track", {
                    "track": track, "request_id": content.get("request_id"),
                })
            else:
                await self.send_json({"type": "error", "request_id": content.get("request_id"), "message": "A valid track is required."})
        elif action == "command_result":
            if self._is_owner():
                reply_channel = content.get("reply_channel")
                if reply_channel:
                    await self.channel_layer.send(reply_channel, {
                        "type": "command.result",
                        "payload": {
                            "type": "command_result",
                            "request_id": content.get("request_id"),
                            "success": content.get("success") is True,
                            "error": content.get("error"),
                        },
                    })
        else:
            await self.send_json({"type": "error", "message": "Unknown action"})

    def _is_owner(self):
        return self.is_player and PLAYER_OWNERS.get(self.user.pk) == self.client_id

    async def _send_command_to_owner(self, command, content=None):
        owner_id = PLAYER_OWNERS.get(self.user.pk)
        target_channel = PLAYER_CLIENTS.get(self.user.pk, {}).get(owner_id)
        if not target_channel:
            await self.send_json({
                "type": "error",
                "request_id": (content or {}).get("request_id"),
                "message": "No active Loopin playback device is connected.",
            })
            return
        payload = {
            "type": "player_command",
            "command": command,
            "position_ms": max(0, int((content or {}).get("position_ms", 0))),
            "revision": int(self.state.get("revision", 0)),
            "target_client_id": owner_id,
            "request_id": (content or {}).get("request_id"),
            "reply_channel": self.channel_name,
        }
        if command in {"play_track", "append_track"}:
            payload["track"] = (content or {}).get("track")
        await self.channel_layer.group_send(
            self.group_name,
            {"type": "player.event", "payload": payload},
        )

    async def command_result(self, event):
        await self.send_json(event["payload"])

    async def player_event(self, event):
        payload = event["payload"]
        if payload.get("exclude_channel") == self.channel_name:
            return
        target = payload.get("target_client_id")
        if target and target != self.client_id:
            return
        if payload.get("type") in {"player_state", "playback_event", "queue", "lyrics"}:
            self.state = self._merge_state(payload)
            PLAYER_STATES[self.user.pk] = self.state
        await self.send_json(payload)

    async def _broadcast_state(self, state):
        current = PLAYER_STATES.get(self.user.pk, self.state)
        payload = {
            "type": "player_state",
            "track": state.get("track", current.get("track")),
            "position_ms": max(0, int(state.get("position_ms", current.get("position_ms", 0)))),
            "duration_ms": max(0, int(state.get("duration_ms", current.get("duration_ms", 0)))),
            "playing": bool(state.get("playing", current.get("playing", False))),
            "queue": state.get("queue", current.get("queue", [])),
            "lyrics": state.get("lyrics", current.get("lyrics")),
            "revision": int(current.get("revision", 0)) + 1,
        }
        self.state = payload
        PLAYER_STATES[self.user.pk] = payload
        await self.channel_layer.group_send(
            self.group_name, {"type": "player.event", "payload": payload}
        )

    async def _broadcast_lyrics(self, content):
        current = PLAYER_STATES.get(self.user.pk, self.state)
        payload = {
            "type": "lyrics",
            "track_id": content.get("track_id"),
            "lyrics": content.get("lyrics"),
            "revision": int(current.get("revision", 0)) + 1,
        }
        updated = dict(current)
        updated["lyrics"] = payload["lyrics"]
        updated["revision"] = payload["revision"]
        self.state = updated
        PLAYER_STATES[self.user.pk] = updated
        await self.channel_layer.group_send(
            self.group_name, {"type": "player.event", "payload": payload}
        )

    async def _broadcast_queue(self, queue):
        current = PLAYER_STATES.get(self.user.pk, self.state)
        payload = {
            "type": "queue",
            "queue": queue,
            "revision": int(current.get("revision", 0)) + 1,
        }
        updated = dict(current)
        updated["queue"] = queue
        updated["revision"] = payload["revision"]
        self.state = updated
        PLAYER_STATES[self.user.pk] = updated
        await self.channel_layer.group_send(
            self.group_name,
            {"type": "player.event", "payload": payload},
        )

    async def _broadcast_playback_event(self, content):
        event = content.get("event")
        if event not in {"play", "pause", "seek"}:
            await self.send_json({"type": "error", "message": "Unsupported playback event."})
            return

        current = PLAYER_STATES.get(self.user.pk, self.state)
        revision = int(current.get("revision", 0)) + 1
        payload = {"type": "playback_event", "event": event, "revision": revision}
        if event == "seek":
            try:
                payload["position_ms"] = max(0, int(content.get("position_ms", 0)))
            except (TypeError, ValueError):
                await self.send_json({"type": "error", "message": "A valid seek position is required."})
                return
        else:
            payload["playing"] = event == "play"

        if content.get("track_id") is not None:
            payload["track_id"] = str(content.get("track_id"))

        updated = dict(current)
        updated["revision"] = revision
        if event == "seek":
            updated["position_ms"] = payload["position_ms"]
        else:
            updated["playing"] = payload["playing"]
        self.state = updated
        PLAYER_STATES[self.user.pk] = updated
        await self.channel_layer.group_send(
            self.group_name,
            {"type": "player.event", "payload": payload},
        )

    def _merge_state(self, payload):
        merged = dict(self.state)
        if payload.get("type") == "player_state":
            merged.update({
                key: payload[key]
                for key in ("track", "position_ms", "duration_ms", "playing", "queue", "lyrics", "revision")
                if key in payload
            })
        elif payload.get("type") == "queue":
            merged["queue"] = payload.get("queue", [])
            if "revision" in payload:
                merged["revision"] = payload["revision"]
        elif payload.get("type") == "lyrics":
            merged["lyrics"] = payload.get("lyrics")
            if "revision" in payload:
                merged["revision"] = payload["revision"]
        elif payload.get("type") == "playback_event":
            if payload.get("event") == "seek" and "position_ms" in payload:
                merged["position_ms"] = payload["position_ms"]
            elif payload.get("event") in {"play", "pause"}:
                merged["playing"] = payload.get("event") == "play"
            if "revision" in payload:
                merged["revision"] = payload["revision"]
        return merged

    async def _authenticate(self):
        query = self.scope.get("query_string", b"").decode()
        raw_token = next(
            (part.split("=", 1)[1] for part in query.split("&") if part.startswith("token=")),
            None,
        )
        if not raw_token:
            return None
        try:
            auth = JWTAuthentication()
            validated = auth.get_validated_token(raw_token)
            return await database_sync_to_async(auth.get_user)(validated)
        except (AuthenticationFailed, Exception):
            return None
