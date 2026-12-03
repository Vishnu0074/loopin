import asyncio
import json
import time
import uuid
from django.db import transaction
from urllib.parse import parse_qs

from channels.db import database_sync_to_async
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from rest_framework_simplejwt.authentication import JWTAuthentication
from rest_framework_simplejwt.exceptions import AuthenticationFailed

from .models import ListenTogetherRoom


class ListenTogetherConsumer(AsyncJsonWebsocketConsumer):
    @staticmethod
    def _initial_live_state(room_state):
        state = dict(room_state or {})
        defaults = {
            "track": None,
            "position_ms": 0,
            "duration_ms": 0,
            "playing": False,
            "queue": [],
            "current_index": 0,
            "revision": 0,
            "server_time_ms": int(time.time() * 1000),
        }
        for key, value in defaults.items():
            state.setdefault(key, value)
        return state

    async def connect(self):
        query = parse_qs(self.scope.get("query_string", b"").decode())
        self.user = await self._authenticate((query.get("token") or [None])[0])
        self.code = self.scope["url_route"]["kwargs"]["code"].upper()
        self.room = await self._get_room(self.code)
        if self.user is None or self.room is None or not self.room["is_active"]:
            await self.close(code=4401 if self.user is None else 4404)
            return

        # Each socket owns an in-memory authoritative snapshot. Initialize it
        # from the persisted room state before sending welcome or accepting
        # the first heartbeat/playback event. Without this, the first host
        # heartbeat raises AttributeError and the room silently stops syncing.
        self._live_state = self._initial_live_state(self.room.get("state"))
        self._last_heartbeat_persist = 0

        self.is_host = self.room["host_id"] == self.user.pk
        self.is_co_host = False
        self.group_name = f"listen_{self.code}"
        self.client_id = uuid.uuid4().hex[:12]
        await self.channel_layer.group_add(self.group_name, self.channel_name)
        await self.accept()
        participants = await self._register_participant(
            self.code, self.client_id, self.user.pk,
            self.user.get_username(),
            self.user.get_full_name() or self.user.get_username(),
            self.is_host,
        )
        self.is_co_host = any(
            item.get("client_id") == self.client_id and item.get("is_co_host") is True
            for item in participants
        )
        await self.send_json({
            "type": "welcome", "code": self.code, "is_host": self.is_host,
            "is_co_host": self.is_co_host,
            "can_control": self.is_host or self.is_co_host,
            "host_name": self.room["host_name"], "state": self.room["state"],
            "suggestions": self.room["suggestions"],
            "participants": participants,
            "server_time_ms": int(time.time() * 1000),
        })
        await self._broadcast_participants(participants)

    async def disconnect(self, close_code):
        if getattr(self, "group_name", None):
            participants = await self._remove_participant(self.code, self.client_id)
            await self.channel_layer.group_discard(self.group_name, self.channel_name)
            await self._broadcast_participants(participants)

    async def receive(self, text_data=None, bytes_data=None):
        if bytes_data is not None:
            if not self.is_host or len(bytes_data) > 4096:
                await self._error("Invalid system-audio frame.")
                return
            await self.channel_layer.group_send(self.group_name, {
                "type": "room.audio_frame", "frame": bytes_data,
            })
            return
        if text_data is not None:
            await self.receive_json(json.loads(text_data))

    async def room_audio_frame(self, event):
        if not self.is_host:
            await self.send(bytes_data=event["frame"])

    async def receive_json(self, content, **kwargs):
        action = content.get("action")
        if action == "ping":
            await self.send_json({"type": "pong", "client_time_ms": content.get("client_time_ms"), "server_time_ms": int(time.time() * 1000)})
            return

        if action == "presence":
            participants = await self._touch_participant(self.code, self.client_id)
            await self._broadcast_participants(participants)
            return

        if action == "suggest":
            track = content.get("track")
            if not isinstance(track, dict) or not track.get("id") or not track.get("title"):
                await self._error("A valid song is required.")
                return
            suggestion = {
                "id": uuid.uuid4().hex[:12], "track": self._safe_track(track),
                "user": self.user.get_username(), "created_at_ms": int(time.time() * 1000),
            }
            saved = await self._add_suggestion(self.code, suggestion)
            if not saved:
                await self._error("This room has ended.")
                return
            await self.channel_layer.group_send(self.group_name, {"type": "room.event", "payload": {"type": "suggestions", "suggestions": saved}})
            await self.send_json({"type": "suggestion_sent", "suggestion_id": suggestion["id"]})
            return

        if action == "set_role":
            if not self.is_host:
                await self._error("Only the host can change participant roles.")
                return
            role = str(content.get("role", "listener")).strip().lower()
            if role not in {"co_host", "listener"}:
                await self._error("Invalid role.")
                return
            is_co_host = role == "co_host"
            target_user_id = content.get("user_id")
            target_username = content.get("username")
            participants = await self._set_participant_role(
                self.code, target_user_id, target_username, is_co_host,
            )
            if participants is None:
                await self._error("Participant not found.")
                return
            await self.channel_layer.group_send(self.group_name, {
                "type": "room.event",
                "payload": {
                    "type": "role_update",
                    "target_user_id": target_user_id,
                    "target_username": target_username,
                    "is_co_host": is_co_host,
                    "role": role,
                    "participants": participants,
                },
            })
            return

        if action == "end_room" and not self.is_host:
            await self._error("Only the host can end this room.")
            return

        if action in {"playback", "queue_update", "suggestion_decision"} and not (self.is_host or self.is_co_host):
            await self._error("Only the host or a co-host can control this room.")
            return

        if action == "heartbeat":
            if not self.is_host:
                await self._error("Only the host can publish playback state.")
                return
            state = self._build_live_snapshot(content)
            now_ms = int(time.time() * 1000)
            await self.channel_layer.group_send(self.group_name, {"type": "room.event", "payload": {"type": "snapshot", "state": state}})
            if now_ms - self._last_heartbeat_persist >= 15000:
                asyncio.create_task(self._save_live_state(self.code, state))
                self._last_heartbeat_persist = now_ms
            return

        if action == "playback":
            event = content.get("event")
            if event not in {"play", "pause", "seek", "track"}:
                await self._error("Unsupported playback event.")
                return
            state = self._build_playback_state(content)
            if state is None:
                await self._error('A valid track is required.')
                return
            await self.channel_layer.group_send(self.group_name, {
                "type": "room.event", "payload": {
                    "type": "playback", "event": event, "state": state,
                    "target_epoch_ms": state["target_epoch_ms"],
                },
            })
            asyncio.create_task(self._save_live_state(self.code, state))
            return

        if action == "queue_update":
            queue = content.get("queue")
            index = content.get("current_index", 0)
            if not isinstance(queue, list) or len(queue) > 100 or not isinstance(index, int):
                await self._error("Invalid queue.")
                return
            state = self._build_queue_state(queue, index)
            await self.channel_layer.group_send(self.group_name, {"type": "room.event", "payload": {"type": "queue_update", "state": state}})
            asyncio.create_task(self._save_live_state(self.code, state))
            return

        if action == "suggestion_decision":
            suggestion_id = str(content.get("suggestion_id", ""))
            decision = content.get("decision")
            result = await self._decide_suggestion(self.code, suggestion_id)
            if result is None:
                await self._error("Suggestion not found.")
                return
            await self.channel_layer.group_send(self.group_name, {"type": "room.event", "payload": {
                "type": "suggestion_decided", "suggestion_id": suggestion_id,
                "decision": decision if decision in {"added", "dismissed"} else "dismissed",
                "suggestions": result,
            }})
            if decision == "added" and isinstance(content.get("queue"), list):
                state = self._build_queue_state(content["queue"], int(content.get("current_index", 0)))
                await self.channel_layer.group_send(self.group_name, {"type": "room.event", "payload": {"type": "queue_update", "state": state}})
                asyncio.create_task(self._save_live_state(self.code, state))
            return

        if action == "end_room":
            await self._close_room(self.code)
            await self.channel_layer.group_send(self.group_name, {"type": "room.event", "payload": {"type": "room_ended"}})
            return

        await self._error("Unknown room action.")

    async def _broadcast_participants(self, participants):
        await self.channel_layer.group_send(self.group_name, {
            "type": "room.event",
            "payload": {"type": "participants_update", "participants": participants},
        })

    @database_sync_to_async
    def _register_participant(self, code, client_id, user_id, username, display_name, is_host):
        now_ms = int(time.time() * 1000)
        cutoff = now_ms - 35000
        with transaction.atomic():
            room = ListenTogetherRoom.objects.select_for_update().filter(code=code, is_active=True).first()
            if room is None:
                return []
            active = [
                item for item in (room.participants or [])
                if int(item.get("last_seen_ms", 0)) >= cutoff
                and item.get("client_id") != client_id
            ]
            existing_co_host = any(
                (item.get("user_id") == user_id or item.get("username") == username)
                and item.get("is_co_host") is True
                for item in active
            )
            is_co_host = False if is_host else existing_co_host
            active.append({
                "client_id": client_id, "user_id": user_id,
                "username": username, "display_name": display_name,
                "is_host": bool(is_host),
                "is_co_host": is_co_host,
                "can_control": bool(is_host or is_co_host),
                "role": "host" if is_host else ("co_host" if is_co_host else "listener"),
                "joined_at_ms": now_ms,
                "last_seen_ms": now_ms,
            })
            room.participants = active[:100]
            room.save(update_fields=["participants", "updated_at"])
            return room.participants

    @database_sync_to_async
    def _touch_participant(self, code, client_id):
        now_ms = int(time.time() * 1000)
        cutoff = now_ms - 35000
        with transaction.atomic():
            room = ListenTogetherRoom.objects.select_for_update().filter(code=code, is_active=True).first()
            if room is None:
                return []
            participants = [
                item for item in (room.participants or [])
                if int(item.get("last_seen_ms", 0)) >= cutoff
            ]
            for item in participants:
                if item.get("client_id") == client_id:
                    item["last_seen_ms"] = now_ms
            room.participants = participants
            room.save(update_fields=["participants", "updated_at"])
            return participants

    @database_sync_to_async
    def _remove_participant(self, code, client_id):
        now_ms = int(time.time() * 1000)
        cutoff = now_ms - 35000
        with transaction.atomic():
            room = ListenTogetherRoom.objects.select_for_update().filter(code=code).first()
            if room is None:
                return []
            room.participants = [
                item for item in (room.participants or [])
                if item.get("client_id") != client_id
                and int(item.get("last_seen_ms", 0)) >= cutoff
            ]
            room.save(update_fields=["participants", "updated_at"])
            return room.participants

    @database_sync_to_async
    def _set_participant_role(self, code, target_user_id, target_username, is_co_host):
        with transaction.atomic():
            room = ListenTogetherRoom.objects.select_for_update().filter(code=code, is_active=True).first()
            if room is None:
                return None
            participants = list(room.participants or [])
            matched = False
            for item in participants:
                if item.get("is_host") is True:
                    continue
                same_user = (
                    (target_user_id is not None and item.get("user_id") == target_user_id)
                    or (target_username and item.get("username") == target_username)
                )
                if same_user:
                    item["is_co_host"] = bool(is_co_host)
                    item["can_control"] = bool(is_co_host)
                    item["role"] = "co_host" if is_co_host else "listener"
                    matched = True
            if not matched:
                return None
            room.participants = participants
            room.save(update_fields=["participants", "updated_at"])
            return participants

    async def room_event(self, event):
        payload = dict(event["payload"])
        if payload.get("type") in {"playback", "snapshot", "queue_update"} and isinstance(payload.get("state"), dict):
            self._live_state = dict(payload["state"])
        if payload.get("type") == "role_update":
            target_uid = payload.get("target_user_id")
            target_uname = payload.get("target_username")
            is_target = (
                (target_uid is not None and target_uid == self.user.pk)
                or (target_uname and target_uname == self.user.get_username())
            )
            if is_target and not self.is_host:
                self.is_co_host = bool(payload.get("is_co_host"))
                await self.send_json({
                    "type": "role_update",
                    "is_co_host": self.is_co_host,
                    "can_control": self.is_host or self.is_co_host,
                    "role": "co_host" if self.is_co_host else "listener",
                    "participants": payload.get("participants", []),
                })
                return
            await self.send_json({
                "type": "participants_update",
                "participants": payload.get("participants", []),
            })
            return
        await self.send_json(payload)

    async def _error(self, message):
        await self.send_json({"type": "error", "message": message})

    @staticmethod
    def _safe_track(track):
        allowed = ("id", "title", "artist", "album", "image_url", "language", "genre", "tempo", "duration_seconds", "lyrics_id", "isrc")
        return {key: track[key] for key in allowed if key in track and isinstance(track[key], (str, int, float, type(None)))}

    async def _authenticate(self, raw_token):
        if not raw_token:
            return None
        try:
            auth = JWTAuthentication()
            validated = auth.get_validated_token(raw_token)
            return await database_sync_to_async(auth.get_user)(validated)
        except Exception:
            return None

    @database_sync_to_async
    def _get_room(self, code):
        room = ListenTogetherRoom.objects.select_related("host").filter(code=code, is_active=True).first()
        if room is None:
            return None
        return {"host_id": room.host_id, "host_name": room.host.get_full_name() or room.host.username,
                "is_active": room.is_active, "state": room.state or {}, "suggestions": room.suggestions or [],
                "participants": room.participants or []}

    @database_sync_to_async
    def _add_suggestion(self, code, suggestion):
        room = ListenTogetherRoom.objects.filter(code=code, is_active=True).first()
        if room is None:
            return None
        items = list(room.suggestions or [])
        if any(item.get("track", {}).get("id") == suggestion["track"]["id"] for item in items):
            return items
        items.append(suggestion)
        room.suggestions = items[-50:]
        room.save(update_fields=["suggestions", "updated_at"])
        return room.suggestions


    def _build_playback_state(self, content):
        state = dict(self._live_state or {})
        event = content.get("event")
        if event == "track":
            track = content.get("track")
            if not isinstance(track, dict) or not track.get("id"):
                return None
            state["track"] = self._safe_track(track)
            state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
            state["playing"] = bool(content.get("playing", True))
            if isinstance(content.get("current_index"), int):
                state["current_index"] = max(0, content["current_index"])
        elif event == "seek":
            state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
        elif event in {"play", "pause"}:
            state["playing"] = event == "play"
            if content.get("position_ms") is not None:
                state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
        now_ms = int(time.time() * 1000)
        requested_target = content.get("target_epoch_ms")
        try:
            requested_target = int(requested_target)
        except (TypeError, ValueError):
            requested_target = 0
        state["target_epoch_ms"] = requested_target if now_ms < requested_target <= now_ms + 5000 else now_ms + 350
        state["revision"] = int(state.get("revision", 0)) + 1
        state["server_time_ms"] = now_ms
        self._live_state = state
        return state

    @database_sync_to_async
    def _update_state(self, code, content):
        room = ListenTogetherRoom.objects.filter(code=code, is_active=True).first()
        if room is None:
            return None
        state = dict(room.state or {})
        event = content.get("event")
        if event == "track":
            track = content.get("track")
            if not isinstance(track, dict) or not track.get("id"):
                return None
            state["track"] = self._safe_track(track)
            state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
            state["playing"] = bool(content.get("playing", True))
            if isinstance(content.get("current_index"), int):
                state["current_index"] = max(0, content["current_index"])
        elif event == "seek":
            state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
        elif event in {"play", "pause"}:
            state["playing"] = event == "play"
            if event == "pause" and content.get("position_ms") is not None:
                state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
        state["revision"] = int(state.get("revision", 0)) + 1
        state["server_time_ms"] = int(time.time() * 1000)
        requested_target = content.get("target_epoch_ms")
        try:
            requested_target = int(requested_target)
        except (TypeError, ValueError):
            requested_target = 0
        now_ms = state["server_time_ms"]
        state["target_epoch_ms"] = requested_target if now_ms < requested_target <= now_ms + 5000 else now_ms + 450
        room.state = state
        room.save(update_fields=["state", "updated_at"])
        return state



    def _build_queue_state(self, queue, index):
        state = dict(self._live_state or {})
        state["queue"] = [
            self._safe_track(track) for track in queue
            if isinstance(track, dict) and track.get("id")
        ][:100]
        state["current_index"] = max(0, min(index, max(0, len(state["queue"]) - 1)))
        state["revision"] = int(state.get("revision", 0)) + 1
        state["server_time_ms"] = int(time.time() * 1000)
        self._live_state = state
        return state

    def _build_live_snapshot(self, content):
        state = dict(self._live_state or {})
        state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
        state["playing"] = content.get("playing") is True
        now_ms = int(time.time() * 1000)
        if state["playing"]:
            try:
                sampled_at = int(content.get("sampled_at_server_ms", now_ms))
            except (TypeError, ValueError):
                sampled_at = now_ms
            state["position_ms"] = min(86400000, state["position_ms"] + max(0, min(now_ms - sampled_at, 5000)))
        if isinstance(content.get("track"), dict) and content["track"].get("id"):
            state["track"] = self._safe_track(content["track"])
        if isinstance(content.get("queue"), list):
            state["queue"] = [
                self._safe_track(track) for track in content["queue"]
                if isinstance(track, dict) and track.get("id")
            ][:100]
            state["current_index"] = max(
                0, min(int(content.get("current_index", 0)), max(0, len(state["queue"]) - 1))
            )
        state["revision"] = int(state.get("revision", 0)) + 1
        state["server_time_ms"] = now_ms
        self._live_state = state
        return state

    @database_sync_to_async
    def _save_live_state(self, code, state):
        ListenTogetherRoom.objects.filter(code=code, is_active=True).update(state=state)

    @database_sync_to_async
    def _heartbeat(self, code, content):
        room = ListenTogetherRoom.objects.filter(code=code, is_active=True).first()
        if room is None:
            return None
        state = dict(room.state or {})
        state["position_ms"] = max(0, min(int(content.get("position_ms", 0)), 86400000))
        state["playing"] = content.get("playing") is True
        if isinstance(content.get("track"), dict) and content["track"].get("id"):
            state["track"] = self._safe_track(content["track"])
        if isinstance(content.get("queue"), list):
            state["queue"] = [self._safe_track(track) for track in content["queue"] if isinstance(track, dict) and track.get("id")][:100]
            state["current_index"] = max(0, min(int(content.get("current_index", 0)), max(0, len(state["queue"]) - 1)))
        state["revision"] = int(state.get("revision", 0)) + 1
        state["server_time_ms"] = int(time.time() * 1000)
        room.state = state
        room.save(update_fields=["state", "updated_at"])
        return state

    @database_sync_to_async
    def _update_queue(self, code, queue, index):
        room = ListenTogetherRoom.objects.filter(code=code, is_active=True).first()
        if room is None:
            return None
        state = dict(room.state or {})
        state["queue"] = [self._safe_track(track) for track in queue if isinstance(track, dict) and track.get("id")]
        state["current_index"] = max(0, min(index, max(0, len(state["queue"]) - 1)))
        state["revision"] = int(state.get("revision", 0)) + 1
        state["server_time_ms"] = int(time.time() * 1000)
        room.state = state
        room.save(update_fields=["state", "updated_at"])
        return state

    @database_sync_to_async
    def _decide_suggestion(self, code, suggestion_id):
        room = ListenTogetherRoom.objects.filter(code=code, is_active=True).first()
        if room is None:
            return None
        room.suggestions = [item for item in (room.suggestions or []) if item.get("id") != suggestion_id]
        room.save(update_fields=["suggestions", "updated_at"])
        return room.suggestions

    @database_sync_to_async
    def _close_room(self, code):
        ListenTogetherRoom.objects.filter(code=code, is_active=True).update(is_active=False)
