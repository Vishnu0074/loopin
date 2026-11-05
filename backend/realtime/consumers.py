import json

from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.db import database_sync_to_async
from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import AuthenticationFailed


PLAYER_STATES = {}


class PlayerConsumer(AsyncJsonWebsocketConsumer):
    """Per-user real-time player bus for Flutter, VS Code and Antigravity."""

    async def connect(self):
        self.user = await self._authenticate()
        if self.user is None:
            await self.close(code=4401)
            return

        self.group_name = f"player_{self.user.pk}"
        await self.channel_layer.group_add(self.group_name, self.channel_name)
        self.state = PLAYER_STATES.setdefault(self.user.pk, {
            "type": "player_state",
            "track": None,
            "position_ms": 0,
            "duration_ms": 0,
            "playing": False,
            "queue": [],
            "lyrics": None,
        })
        await self.accept()
        await self.send_json(self.state)

    async def disconnect(self, close_code):
        if hasattr(self, "group_name"):
            await self.channel_layer.group_discard(self.group_name, self.channel_name)

    async def receive_json(self, content, **kwargs):
        action = content.get("action")
        if action == "subscribe":
            await self.send_json(self.state)
        elif action == "state":
            await self._broadcast_state(content.get("state") or {})
        elif action == "lyrics":
            await self._broadcast_lyrics(content)
        elif action == "queue":
            await self._broadcast_queue(content.get("queue") or [])
        elif action in {"next", "previous"}:
            await self._broadcast_command(action)
        elif action == "play_track":
            track = content.get("track")
            if isinstance(track, dict) and track.get("id"):
                await self._broadcast_command("play_track", {"track": track})
            else:
                await self.send_json({"type": "error", "message": "A valid track is required."})
        elif action in {"play", "pause"}:
            await self._broadcast_playback_command(action)
        elif action == "seek":
            await self._broadcast_seek(int(content.get("position_ms", 0)))
        else:
            await self.send_json({"type": "error", "message": "Unknown action"})

    async def player_event(self, event):
        payload = event["payload"]
        self.state = self._merge_state(payload)
        PLAYER_STATES[self.user.pk] = self.state
        await self.send_json(payload)

    async def _broadcast_state(self, state):
        current_state = PLAYER_STATES.get(self.user.pk, self.state)
        revision = int(current_state.get("revision", 0)) + 1
        payload = {
            "type": "player_state",
            "track": state.get("track", self.state.get("track")),
            "position_ms": int(state.get("position_ms", self.state.get("position_ms", 0))),
            "duration_ms": int(state.get("duration_ms", self.state.get("duration_ms", 0))),
            "playing": bool(state.get("playing", self.state.get("playing", False))),
            "queue": state.get("queue", self.state.get("queue", [])),
            "lyrics": state.get("lyrics", self.state.get("lyrics")),
            "revision": revision,
        }
        await self.channel_layer.group_send(self.group_name, {"type": "player.event", "payload": payload})

    async def _broadcast_lyrics(self, content):
        payload = {"type": "lyrics", "track_id": content.get("track_id"), "lyrics": content.get("lyrics")}
        state = dict(self.state)
        state["lyrics"] = payload.get("lyrics")
        await self._broadcast_state(state)
        await self.channel_layer.group_send(self.group_name, {"type": "player.event", "payload": payload})

    async def _broadcast_queue(self, queue):
        payload = {"type": "queue", "queue": queue}
        await self.channel_layer.group_send(self.group_name, {"type": "player.event", "payload": payload})

    async def _broadcast_command(self, command, extra=None):
        payload = {"type": "player_command", "command": command, "revision": int(self.state.get("revision", 0))}
        if extra:
            payload.update(extra)
        await self.channel_layer.group_send(self.group_name, {"type": "player.event", "payload": payload})

    async def _broadcast_playback_command(self, command):
        state = dict(self.state)
        state["playing"] = command == "play"
        await self._broadcast_state(state)
        await self._broadcast_command(command)

    async def _broadcast_seek(self, position_ms):
        state = dict(self.state)
        state["position_ms"] = max(0, position_ms)
        await self._broadcast_state(state)
        await self._broadcast_command("seek", {"position_ms": state["position_ms"]})

    def _merge_state(self, payload):
        merged = dict(self.state)
        if payload.get("type") == "player_state":
            merged.update({
                key: payload[key]
                for key in ("track", "position_ms", "duration_ms", "playing", "queue", "lyrics")
                if key in payload
            })
        elif payload.get("type") == "queue":
            merged["queue"] = payload.get("queue", [])
        elif payload.get("type") == "lyrics":
            merged["lyrics"] = payload.get("lyrics")
        if "revision" in payload:
            merged["revision"] = int(payload["revision"])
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
