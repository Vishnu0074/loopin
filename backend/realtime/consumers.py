import json

from channels.db import database_sync_to_async
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import AuthenticationFailed


class PlayerConsumer(AsyncJsonWebsocketConsumer):
    """Per-user real-time player bus.

    The connected Flutter player is the playback authority. VS Code/Antigravity
    clients can subscribe to the same stream and issue queue/control commands.
    State is intentionally in-memory for the current single Render instance.
    """

    async def connect(self):
        self.user = await self._authenticate()
        if self.user is None:
            await self.close(code=4401)
            return

        self.group_name = f"player_{self.user.pk}"
        await self.channel_layer.group_add(self.group_name, self.channel_name)
        self.state = {
            "type": "player_state",
            "track": None,
            "position_ms": 0,
            "duration_ms": 0,
            "playing": False,
            "queue": [],
            "lyrics": None,
        }
        await self.accept()
        await self.send_json(self.state)

    async def disconnect(self, close_code):
        if hasattr(self, "group_name"):
            await self.channel_layer.group_discard(self.group_name, self.channel_name)

    async def receive_json(self, content, **kwargs):
        action = content.get("action")

        if action == "subscribe":
            await self.send_json(self.state)
            return

        if action == "state":
            await self._broadcast_state(content.get("state") or {})
            return

        if action == "lyrics":
            await self._broadcast_lyrics(content)
            return

        if action == "queue":
            await self._broadcast_queue(content.get("queue") or [])
            return

        if action == "next":
            await self._broadcast_command("next")
            return

        if action == "previous":
            await self._broadcast_command("previous")
            return

        if action == "play":
            await self._broadcast_command("play")
            return

        if action == "pause":
            await self._broadcast_command("pause")
            return

        if action == "seek":
            await self._broadcast_command("seek", {"position_ms": int(content.get("position_ms", 0))})
            return

        await self.send_json({"type": "error", "message": "Unknown action"})

    async def player_event(self, event):
        payload = event["payload"]
        self.state = self._merge_state(payload)
        await self.send_json(payload)

    async def _broadcast_state(self, state):
        payload = {
            "type": "player_state",
            "track": state.get("track", self.state.get("track")),
            "position_ms": int(state.get("position_ms", self.state.get("position_ms", 0))),
            "duration_ms": int(state.get("duration_ms", self.state.get("duration_ms", 0))),
            "playing": bool(state.get("playing", self.state.get("playing", False))),
            "queue": state.get("queue", self.state.get("queue", [])),
            "lyrics": state.get("lyrics", self.state.get("lyrics")),
        }
        await self.channel_layer.group_send(
            self.group_name, {"type": "player.event", "payload": payload}
        )

    async def _broadcast_lyrics(self, content):
        payload = {
            "type": "lyrics",
            "track_id": content.get("track_id"),
            "lyrics": content.get("lyrics"),
        }
        self.state["lyrics"] = payload
        await self.channel_layer.group_send(
            self.group_name, {"type": "player.event", "payload": payload}
        )

    async def _broadcast_queue(self, queue):
        payload = {"type": "queue", "queue": queue}
        self.state["queue"] = queue
        await self.channel_layer.group_send(
            self.group_name, {"type": "player.event", "payload": payload}
        )

    async def _broadcast_command(self, command, extra=None):
        payload = {"type": "player_command", "command": command}
        if extra:
            payload.update(extra)
        await self.channel_layer.group_send(
            self.group_name, {"type": "player.event", "payload": payload}
        )

    def _merge_state(self, payload):
        merged = dict(self.state)
        if payload.get("type") == "player_state":
            merged.update({k: v for k, v in payload.items() if k in {
                "track", "position_ms", "duration_ms", "playing", "queue", "lyrics"
            }})
        elif payload.get("type") == "queue":
            merged["queue"] = payload.get("queue", [])
        elif payload.get("type") == "lyrics":
            merged["lyrics"] = payload
        return merged

    @database_sync_to_async
    def _authenticate_sync(self):
        return None

    async def _authenticate(self):
        token = self.scope.get("query_string", b"").decode().split("token=", 1)
        if len(token) != 2:
            return None
        raw_token = token[1].split("&", 1)[0]
        try:
            auth = JWTAuthentication()
            validated = auth.get_validated_token(raw_token)
            return await database_sync_to_async(auth.get_user)(validated)
        except (AuthenticationFailed, Exception):
            return None
