from asgiref.sync import async_to_sync
from django.contrib.auth.models import User
from django.test import TransactionTestCase
from rest_framework.test import APITestCase
from rest_framework import status

from .models import ListenTogetherRoom
from .room_consumer import ListenTogetherConsumer


class ListenTogetherStateTests(APITestCase):
    def test_live_state_initialization_fills_missing_fields_and_preserves_saved_state(self):
        saved_track = {"id": "track-1", "title": "Saved Song"}
        state = ListenTogetherConsumer._initial_live_state({
            "track": saved_track,
            "position_ms": 4200,
            "playing": True,
            "revision": 7,
        })

        self.assertEqual(state["track"], saved_track)
        self.assertEqual(state["position_ms"], 4200)
        self.assertTrue(state["playing"])
        self.assertEqual(state["revision"], 7)
        self.assertEqual(state["queue"], [])
        self.assertEqual(state["current_index"], 0)
        self.assertEqual(state["duration_ms"], 0)
        self.assertIn("server_time_ms", state)

    def test_empty_live_state_initialization_is_safe_for_first_heartbeat(self):
        state = ListenTogetherConsumer._initial_live_state(None)
        consumer = ListenTogetherConsumer(scope={})
        consumer._live_state = state

        snapshot = consumer._build_live_snapshot({
            "position_ms": 1200,
            "playing": True,
        })

        self.assertTrue(snapshot["playing"])
        self.assertEqual(snapshot["position_ms"], 1200)
        self.assertEqual(snapshot["revision"], 1)

    def test_live_snapshot_uses_initialized_state_and_advances_revision(self):
        consumer = ListenTogetherConsumer(scope={})
        consumer._live_state = {
            "track": None, "position_ms": 0, "duration_ms": 0,
            "playing": False, "queue": [], "current_index": 0,
            "revision": 0,
        }
        track = {"id": "track-1", "title": "Test Song", "artist": "Test Artist"}
        first = consumer._build_live_snapshot({
            "position_ms": 1200, "playing": True,
            "track": track, "queue": [track], "current_index": 0,
        })
        self.assertEqual(first["track"]["id"], "track-1")
        self.assertTrue(first["playing"])
        self.assertEqual(first["position_ms"], 1200)
        self.assertEqual(first["revision"], 1)

        second = consumer._build_live_snapshot({
            "position_ms": 3200, "playing": True,
            "track": track, "queue": [track], "current_index": 0,
        })
        self.assertEqual(second["revision"], 2)

    def test_playback_event_builds_from_existing_room_snapshot(self):
        consumer = ListenTogetherConsumer(scope={})
        consumer._live_state = {
            "track": {"id": "track-1", "title": "Test Song", "artist": "Test Artist"},
            "position_ms": 5000, "duration_ms": 180000,
            "playing": True, "queue": [], "current_index": 0,
            "revision": 4,
        }
        state = consumer._build_playback_state({
            "event": "pause", "position_ms": 5100,
        })
        self.assertFalse(state["playing"])
        self.assertEqual(state["position_ms"], 5100)
        self.assertEqual(state["revision"], 5)
        self.assertIn("target_epoch_ms", state)


class ListenTogetherParticipantTests(TransactionTestCase):
    def setUp(self):
        self.host = User.objects.create_user(username="presence-host", password="test-pass-123")
        self.listener = User.objects.create_user(username="presence-listener", password="test-pass-123")
        self.room = ListenTogetherRoom.objects.create(
            code="ROOM42", host=self.host, participants=[]
        )
        self.consumer = ListenTogetherConsumer(scope={})

    def test_participants_are_registered_and_presence_is_refreshed(self):
        participants = async_to_sync(self.consumer._register_participant)(
            "ROOM42", "host-client", self.host.pk, "presence-host",
            "Presence Host", True,
        )
        self.assertEqual(len(participants), 1)
        self.assertTrue(participants[0]["is_host"])

        participants = async_to_sync(self.consumer._register_participant)(
            "ROOM42", "listener-client", self.listener.pk, "presence-listener",
            "Presence Listener", False,
        )
        self.assertEqual(len(participants), 2)
        self.assertEqual(
            {item["username"] for item in participants},
            {"presence-host", "presence-listener"},
        )

        refreshed = async_to_sync(self.consumer._touch_participant)(
            "ROOM42", "listener-client"
        )
        self.assertEqual(len(refreshed), 2)

    def test_disconnect_removes_only_the_disconnected_client(self):
        async_to_sync(self.consumer._register_participant)(
            "ROOM42", "host-client", self.host.pk, "presence-host",
            "Presence Host", True,
        )
        async_to_sync(self.consumer._register_participant)(
            "ROOM42", "listener-client", self.listener.pk, "presence-listener",
            "Presence Listener", False,
        )
        remaining = async_to_sync(self.consumer._remove_participant)(
            "ROOM42", "listener-client"
        )
        self.assertEqual(len(remaining), 1)
        self.assertEqual(remaining[0]["client_id"], "host-client")


class ListenTogetherRoomApiTests(APITestCase):
    def setUp(self):
        self.host = User.objects.create_user(username="room-host", password="test-pass-123")
        self.listener = User.objects.create_user(username="room-listener", password="test-pass-123")

    def test_host_can_create_and_fetch_room(self):
        self.client.force_authenticate(self.host)
        created = self.client.post("/api/listen-together/rooms/", {}, format="json")
        self.assertEqual(created.status_code, status.HTTP_201_CREATED)
        code = created.data["code"]
        self.assertEqual(len(code), 6)
        room = ListenTogetherRoom.objects.get(code=code)
        self.assertEqual(room.host_id, self.host.pk)
        self.assertTrue(room.is_active)

        fetched = self.client.get(f"/api/listen-together/rooms/{code}/")
        self.assertEqual(fetched.status_code, status.HTTP_200_OK)
        self.assertTrue(fetched.data["is_host"])

    def test_listener_can_join_but_cannot_end_room(self):
        room = ListenTogetherRoom.objects.create(code="AB12CD", host=self.host, state={"playing": False})
        self.client.force_authenticate(self.listener)
        fetched = self.client.get("/api/listen-together/rooms/AB12CD/")
        self.assertEqual(fetched.status_code, status.HTTP_200_OK)
        self.assertFalse(fetched.data["is_host"])

        ended = self.client.delete("/api/listen-together/rooms/AB12CD/")
        self.assertEqual(ended.status_code, status.HTTP_403_FORBIDDEN)
        room.refresh_from_db()
        self.assertTrue(room.is_active)

    def test_closed_room_is_not_joinable(self):
        ListenTogetherRoom.objects.create(code="CLOSED", host=self.host, is_active=False)
        self.client.force_authenticate(self.listener)
        response = self.client.get("/api/listen-together/rooms/CLOSED/")
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
