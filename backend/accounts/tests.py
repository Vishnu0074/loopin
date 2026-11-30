from django.contrib.auth.models import User
from django.test import TestCase
from django.utils import timezone
from rest_framework.test import APIClient

from listening.models import AudioSettings, LikedSong, ListeningEvent, ListeningHistory
from playlists.models import Playlist, PlaylistSong
from .models import UserProfile


class UserDataControlsTests(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(username='listener', email='listener@example.com', password='safe-password-123')
        self.profile = UserProfile.objects.create(user=self.user, phone_number='+919999999999')
        self.client = APIClient()
        self.client.force_authenticate(self.user)

    def _create_music_data(self):
        LikedSong.objects.create(user=self.user, song_id='liked-1', title='Liked track', artist='Artist')
        ListeningHistory.objects.create(
            user=self.user, song_id='played-1', title='Played track', artist='Artist',
            first_played_at=timezone.now(), last_played_at=timezone.now(), play_count=1,
        )
        ListeningEvent.objects.create(user=self.user, song_id='generated-1', title='Generated', event_type='queue_generate')
        ListeningEvent.objects.create(user=self.user, song_id='disliked-1', title='Disliked', event_type='dislike')
        playlist = Playlist.objects.create(user=self.user, name='My playlist')
        PlaylistSong.objects.create(playlist=playlist, song_id='playlist-1', title='Playlist track', artist='Artist')
        AudioSettings.objects.create(user=self.user)

    def test_reset_recommendations_clears_manifests_but_keeps_library(self):
        self._create_music_data()
        response = self.client.post('/api/auth/data/', {
            'action': 'reset_recommendations', 'password': 'safe-password-123',
        }, format='json')
        self.assertEqual(response.status_code, 200)
        self.profile.refresh_from_db()
        self.assertIsNotNone(self.profile.recommendation_reset_at)
        self.assertFalse(ListeningEvent.objects.filter(user=self.user, event_type='queue_generate').exists())
        self.assertFalse(ListeningEvent.objects.filter(user=self.user, event_type='recommendation').exists())
        self.assertTrue(LikedSong.objects.filter(user=self.user).exists())
        self.assertTrue(ListeningHistory.objects.filter(user=self.user).exists())
        self.assertTrue(Playlist.objects.filter(user=self.user).exists())

    def test_clear_personal_data_preserves_account(self):
        self._create_music_data()
        response = self.client.post('/api/auth/data/', {
            'action': 'clear_personal_data', 'password': 'safe-password-123',
        }, format='json')
        self.assertEqual(response.status_code, 200)
        self.assertTrue(User.objects.filter(pk=self.user.pk).exists())
        self.assertFalse(LikedSong.objects.filter(user=self.user).exists())
        self.assertFalse(ListeningHistory.objects.filter(user=self.user).exists())
        self.assertFalse(ListeningEvent.objects.filter(user=self.user).exists())
        self.assertFalse(Playlist.objects.filter(user=self.user).exists())
        self.assertFalse(AudioSettings.objects.filter(user=self.user).exists())

    def test_delete_account_requires_password_and_deletes_user(self):
        response = self.client.post('/api/auth/data/', {
            'action': 'delete_account', 'password': 'wrong-password',
        }, format='json')
        self.assertEqual(response.status_code, 400)
        self.assertTrue(User.objects.filter(pk=self.user.pk).exists())

        response = self.client.post('/api/auth/data/', {
            'action': 'delete_account', 'password': 'safe-password-123',
        }, format='json')
        self.assertEqual(response.status_code, 200)
        self.assertFalse(User.objects.filter(pk=self.user.pk).exists())

    def test_unknown_action_is_rejected(self):
        response = self.client.post('/api/auth/data/', {
            'action': 'wipe_everything', 'password': 'safe-password-123',
        }, format='json')
        self.assertEqual(response.status_code, 400)


class MusicPreferencesTests(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(
            username='music-listener', email='music@example.com',
            password='safe-password-123',
        )
        self.profile = UserProfile.objects.create(user=self.user, phone_number='+918888888888')
        self.client = APIClient()
        self.client.force_authenticate(self.user)

    def test_preferences_require_at_least_three_languages(self):
        response = self.client.patch('/api/auth/preferences/', {
            'preferred_languages': ['Malayalam', 'English'],
            'preferred_artists': [],
        }, format='json')
        self.assertEqual(response.status_code, 400)
        self.profile.refresh_from_db()
        self.assertFalse(self.profile.onboarding_completed)

    def test_partial_preferences_update_preserves_existing_languages(self):
        self.profile.preferred_languages = ['Malayalam', 'English', 'Hindi']
        self.profile.preferred_artists = ['A R Rahman']
        self.profile.save(update_fields=['preferred_languages', 'preferred_artists'])

        response = self.client.patch('/api/auth/preferences/', {
            'preferred_artists': ['Anirudh'],
        }, format='json')

        self.assertEqual(response.status_code, 200)
        self.profile.refresh_from_db()
        self.assertEqual(self.profile.preferred_languages, ['Malayalam', 'English', 'Hindi'])
        self.assertEqual(self.profile.preferred_artists, ['Anirudh'])

    def test_preferences_save_ordered_languages_and_optional_artists(self):
        response = self.client.patch('/api/auth/preferences/', {
            'preferred_languages': ['Malayalam', 'English', 'Hindi'],
            'preferred_artists': ['A R Rahman'],
        }, format='json')
        self.assertEqual(response.status_code, 200)
        self.profile.refresh_from_db()
        self.assertEqual(self.profile.preferred_languages, ['Malayalam', 'English', 'Hindi'])
        self.assertEqual(self.profile.preferred_artists, ['A R Rahman'])
        self.assertTrue(self.profile.onboarding_completed)
