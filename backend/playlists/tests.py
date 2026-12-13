from django.contrib.auth.models import User
from django.test import TestCase
from rest_framework.test import APIClient

from .models import Playlist


class PlaylistVisibilityTests(TestCase):
    def setUp(self):
        self.owner = User.objects.create_user(
            username='playlist-owner',
            email='owner@example.com',
            password='safe-password-123',
        )
        self.visitor = User.objects.create_user(
            username='playlist-visitor',
            email='visitor@example.com',
            password='safe-password-123',
        )
        self.playlist = Playlist.objects.create(
            user=self.owner,
            name='Road Trip',
        )
        self.owner_client = APIClient()
        self.owner_client.force_authenticate(self.owner)
        self.visitor_client = APIClient()
        self.visitor_client.force_authenticate(self.visitor)

    def test_owner_can_publish_and_unpublish_playlist(self):
        url = f'/api/playlists/{self.playlist.id}/'

        published = self.owner_client.patch(
            url,
            {'is_public': True},
            format='json',
        )
        self.assertEqual(published.status_code, 200)
        self.assertTrue(published.data['is_public'])
        self.assertEqual(
            self.visitor_client.get(url).status_code,
            200,
        )

        private = self.owner_client.patch(
            url,
            {'is_public': False},
            format='json',
        )
        self.assertEqual(private.status_code, 200)
        self.assertFalse(private.data['is_public'])
        self.assertEqual(
            self.visitor_client.get(url).status_code,
            404,
        )

    def test_only_owner_can_change_visibility_and_value_must_be_boolean(self):
        url = f'/api/playlists/{self.playlist.id}/'

        forbidden = self.visitor_client.patch(
            url,
            {'is_public': True},
            format='json',
        )
        self.assertEqual(forbidden.status_code, 404)

        invalid = self.owner_client.patch(
            url,
            {'is_public': 'true'},
            format='json',
        )
        self.assertEqual(invalid.status_code, 400)
        self.playlist.refresh_from_db()
        self.assertFalse(self.playlist.is_public)
