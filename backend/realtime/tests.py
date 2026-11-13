from django.contrib.auth.models import User
from rest_framework.test import APITestCase
from rest_framework import status

from .models import ListenTogetherRoom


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
