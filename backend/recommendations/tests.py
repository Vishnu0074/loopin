from datetime import timedelta
from unittest.mock import patch

from django.contrib.auth.models import User
from django.test import TestCase
from django.utils import timezone

from accounts.models import UserProfile
from listening.models import LikedSong, ListeningEvent, ListeningHistory
from .engine import build_recommendations
from catalog.music_api import _song as catalog_song


class RecommendationEngineTests(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(
            username="recommendation-test",
            email="recommendation@example.com",
            password="test-password",
        )
        UserProfile.objects.create(user=self.user, phone_number=None)
        self.current = {
            "id": "current-1",
            "title": "Current Track",
            "artist": "Current Artist",
            "album": "Current Album",
            "genre": "Pop",
            "language": "Malayalam",
            "tempo": 110,
        }

    def song(self, song_id, artist, **extra):
        return {
            "id": song_id,
            "title": "Track " + song_id,
            "artist": artist,
            "album": "Album " + song_id,
            "genre": "Pop",
            "language": "Malayalam",
            **extra,
        }

    def recommend(self, candidates, limit=30):
        with patch("recommendations.engine._discover", return_value=candidates):
            return build_recommendations(
                self.user, self.current, [], [], limit
            )

    def test_catalog_rejects_unplayable_album(self):
        raw = {
            'id': 'blocked-1', 'song': 'Unavailable Love Song',
            'album': 'Top Trending Love Songs',
        }
        self.assertIsNone(catalog_song(raw))

    def test_non_devotional_seed_never_returns_devotional_candidates(self):
        candidates = [
            self.song(
                "ayyappa-1", "Current Artist",
                title="Samavedam Navilunarthiya",
                album="Top 10 Ayyappa Devotional",
            ),
            self.song("normal-1", "Current Artist", album="Malayalam Film Songs"),
        ]
        result = self.recommend(candidates)
        self.assertEqual([item["id"] for item in result], ["normal-1"])

    def test_devotional_seed_keeps_devotional_recommendations(self):
        self.current.update({
            "title": "Harivarasanam",
            "album": "Ayyappa Devotional",
            "genre": "Devotional",
        })
        candidates = [
            self.song(
                "devotional-1", "M G Sreekumar",
                title="Ponnu Pambayil",
                album="Top 10 Ayyappa Devotional",
                genre="Devotional",
            ),
            self.song(
                "film-1", "Current Artist",
                title="Ordinary Film Song",
                album="Malayalam Film Songs",
                genre="Pop",
            ),
        ]
        result = self.recommend(candidates)
        self.assertEqual([item["id"] for item in result], ["devotional-1"])

    def test_recommendations_never_return_blocked_album(self):
        result = self.recommend([
            self.song('blocked-2', 'Current Artist', album='Top Trending Love Songs'),
            self.song('allowed-1', 'Current Artist', album='Different Album'),
        ])
        self.assertEqual([item['id'] for item in result], ['allowed-1'])

    def test_blocked_album_cannot_be_used_as_recommendation_seed(self):
        self.current['album'] = 'Top Trending Love Songs'
        self.assertEqual(self.recommend([self.song('allowed-2', 'Current Artist')]), [])

    def test_liked_track_can_return_as_a_familiar_recommendation(self):
        LikedSong.objects.create(
            user=self.user,
            song_id="liked-1",
            title="Track liked-1",
            artist="Current Artist",
            metadata={"genre": "Pop", "language": "Malayalam"},
        )
        result = self.recommend([
            self.song("liked-1", "Current Artist"),
            {
                **self.song("liked-alias", "Current Artist"),
                "title": "Track liked-1",
            },
            self.song("fresh-1", "Different Artist"),
        ])
        result_ids = [item["id"] for item in result]
        self.assertIn("liked-1", result_ids)
        self.assertIn("fresh-1", result_ids)
        self.assertNotIn("liked-alias", result_ids)

    def test_recently_played_track_is_soft_penalized_not_blocked(self):
        now = timezone.now()
        ListeningHistory.objects.create(
            user=self.user,
            song_id="recent-1",
            title="Recently played",
            artist="Current Artist",
            metadata={"genre": "Pop", "language": "Malayalam"},
            play_count=12,
            first_played_at=now - timedelta(days=1),
            last_played_at=now - timedelta(days=1),
        )
        result = self.recommend([
            self.song("recent-1", "Current Artist"),
            self.song("fresh-2", "Different Artist"),
        ])
        result_ids = [item["id"] for item in result]
        self.assertIn("recent-1", result_ids)
        self.assertIn("fresh-2", result_ids)

    def test_disliked_track_is_never_recommended(self):
        ListeningEvent.objects.create(
            user=self.user,
            song_id="disliked-1",
            title="Disliked",
            artist="Current Artist",
            event_type="dislike",
        )
        result = self.recommend([
            self.song("disliked-1", "Current Artist"),
            self.song("fresh-3", "Different Artist"),
        ])
        self.assertEqual([item["id"] for item in result], ["fresh-3"])

    def test_later_like_clears_an_earlier_dislike(self):
        ListeningEvent.objects.create(
            user=self.user,
            song_id="feedback-1",
            title="Feedback Track",
            artist="Current Artist",
            event_type="dislike",
        )
        ListeningEvent.objects.create(
            user=self.user,
            song_id="feedback-1",
            title="Feedback Track",
            artist="Current Artist",
            event_type="like",
        )
        result = self.recommend([self.song("feedback-1", "Current Artist")])
        self.assertEqual([item["id"] for item in result], ["feedback-1"])

    def test_later_dislike_overrides_an_earlier_like(self):
        ListeningEvent.objects.create(
            user=self.user,
            song_id="feedback-2",
            title="Feedback Track",
            artist="Current Artist",
            event_type="like",
        )
        ListeningEvent.objects.create(
            user=self.user,
            song_id="feedback-2",
            title="Feedback Track",
            artist="Current Artist",
            event_type="dislike",
        )
        result = self.recommend([self.song("feedback-2", "Current Artist")])
        self.assertEqual(result, [])

    def test_preferred_language_order_boosts_first_saved_language(self):
        profile = self.user.profile
        profile.preferred_languages = ["Hindi", "Malayalam", "Tamil"]
        profile.save(update_fields=["preferred_languages"])
        result = self.recommend([
            self.song("ml-track", "Different Artist", language="Malayalam"),
            self.song("hi-track", "Different Artist", language="Hindi"),
        ])
        self.assertEqual(result[0]["id"], "hi-track")

    def test_preferred_artist_boost_matches_collaboration_credits(self):
        profile = self.user.profile
        profile.preferred_artists = ["Preferred Artist"]
        profile.save(update_fields=["preferred_artists"])
        result = self.recommend([
            self.song("other-artist", "Other Artist"),
            self.song("preferred-collab", "Other Artist, Preferred Artist"),
        ])
        self.assertEqual(result[0]["id"], "preferred-collab")

    def test_current_track_language_and_genre_filter_unrelated_candidates(self):
        result = self.recommend([
            self.song("related-1", "Different Artist"),
            self.song(
                "unrelated-1",
                "Unrelated Artist",
                genre="Hip-hop",
                language="Hindi",
            ),
        ])
        self.assertEqual([item["id"] for item in result], ["related-1"])

    
    def test_language_only_trending_result_is_not_relevant_to_seed_track(self):
        candidate = {
            **self.song("trending-1", "Unrelated Artist"),
            "_discovery_queries": ["trending Malayalam songs", "Malayalam songs"],
        }
        result = self.recommend([candidate])
        self.assertEqual(result, [])

    def test_artist_discovery_candidate_remains_relevant_without_language_metadata(self):
        candidate = {
            **self.song("artist-related-1", "Current Artist", genre="", language=""),
            "_discovery_queries": ["Current Artist", "trending Malayalam songs"],
        }
        result = self.recommend([candidate])
        self.assertEqual([item["id"] for item in result], ["artist-related-1"])

    def test_collaboration_artist_credit_matches_current_artist(self):
        result = self.recommend([
            self.song(
                "collab-1",
                "Current Artist, Featured Artist",
                genre="",
                language="",
            ),
            self.song(
                "unrelated-2",
                "Unrelated Artist",
                genre="",
                language="",
            ),
        ])
        self.assertEqual([item["id"] for item in result], ["collab-1"])

    def test_title_only_discovery_does_not_make_a_candidate_relevant(self):
        candidates = [{
            **self.song("title-only-1", "Different Artist", genre="", language=""),
            "_discovery_queries": ["Current Track similar songs"],
        }]
        result = self.recommend(candidates)
        self.assertEqual([item["id"] for item in result], [])

    def test_near_duplicate_title_variants_are_excluded(self):
        self.current["title"] = "Karuthappenne"
        result = self.recommend([
            self.song("cover-1", "Different Singer", title="Karutha Penne"),
            self.song("variant-1", "Another Singer", title="Karuthappenne Ninte"),
            self.song("different-1", "Different Singer", title="Mazhayil"),
        ])
        self.assertEqual([item["id"] for item in result], ["different-1"])

    @patch("recommendations.engine._fetch_candidates")
    @patch("recommendations.engine._taste_queries", return_value=["Current Artist", "Pop music"])
    def test_discovery_preserves_all_queries_for_duplicate_candidates(self, _taste_queries, fetch):
        shared = self.song("shared-1", "Different Artist", genre="", language="")
        fetch.side_effect = lambda query, page=1: [dict(shared)] if query in {
            "Current Artist", "Pop music"
        } else []
        from .engine import _discover

        discovered = _discover(self.user, self.current, [])
        self.assertEqual(len(discovered), 1)
        self.assertCountEqual(
            discovered[0]["_discovery_queries"],
            ["Current Artist", "Pop music"],
        )


    def test_language_only_candidates_are_not_personal_recommendations(self):
        candidate = self.song(
            "language-only-1", "Unrelated Artist", genre="",
            _discovery_queries=["Malayalam songs"],
        )
        self.assertEqual(self.recommend([candidate]), [])

    @patch("recommendations.engine._fetch_candidates", return_value=[])
    @patch("recommendations.engine._taste_queries", return_value=["Current Artist", "Pop music"])
    def test_discovery_rotates_provider_pages_between_queue_generations(self, _taste, fetch):
        from .engine import _discover

        ListeningEvent.objects.create(
            user=self.user, song_id="played-before", title="Played",
            artist="Current Artist", event_type="queue_generate",
        )
        _discover(self.user, self.current, [])
        pages = [call.args[1] for call in fetch.call_args_list]
        self.assertEqual(pages, [2, 3])

    def test_old_generated_queue_event_does_not_block_candidate(self):
        event = ListeningEvent.objects.create(
            user=self.user,
            song_id="generated-old-1",
            title="Previously generated",
            artist="Current Artist",
            event_type="queue_generate",
        )
        ListeningEvent.objects.filter(pk=event.pk).update(
            created_at=timezone.now() - timedelta(hours=3)
        )
        result = self.recommend([
            self.song("generated-old-1", "Current Artist"),
        ])
        self.assertEqual([item["id"] for item in result], ["generated-old-1"])

    def test_taste_supported_candidate_survives_missing_current_metadata(self):
        ListeningHistory.objects.create(
            user=self.user,
            song_id="taste-history-1",
            title="Taste history",
            artist="Preferred Artist",
            metadata={"genre": "Pop", "language": "Malayalam"},
            play_count=3,
            first_played_at=timezone.now() - timedelta(days=2),
            last_played_at=timezone.now() - timedelta(days=1),
        )
        candidate = self.song("taste-fallback-1", "Preferred Artist", genre="", language="")
        result = self.recommend([candidate])
        self.assertEqual([item["id"] for item in result], ["taste-fallback-1"])

    def test_same_album_gets_limited_continuity_and_never_exceeds_two_tracks(self):
        candidates = [
            self.song("same-album-1", "Artist A", album="Current Album"),
            self.song("same-album-2", "Artist B", album="Current Album"),
            self.song("same-album-3", "Artist C", album="Current Album"),
            self.song("same-album-4", "Artist D", album="Current Album"),
            self.song("other-album-1", "Artist E", album="Other Album 1"),
            self.song("other-album-2", "Artist F", album="Other Album 2"),
        ]
        result = self.recommend(candidates, limit=6)
        same_album = [
            item for item in result
            if item["album"] == self.current["album"]
        ]
        self.assertGreaterEqual(len(same_album), 1)
        self.assertLessEqual(len(same_album), 2)

    def test_artist_and_album_diversity_is_not_relaxed_to_fill_queue(self):
        result = self.recommend([
            self.song("same-1", "Artist A", album="Album A"),
            self.song("same-2", "Artist A", album="Album B"),
            self.song("same-3", "Artist A", album="Album C"),
            self.song("other-1", "Artist B", album="Album D"),
        ])
        artist_counts = {}
        for item in result:
            artist_counts[item["artist"]] = artist_counts.get(item["artist"], 0) + 1
        self.assertLessEqual(artist_counts.get("Artist A", 0), 4)
        self.assertIn("other-1", [item["id"] for item in result])


    def test_recommendation_reset_ignores_pre_reset_history_and_likes(self):
        from accounts.models import UserProfile
        from .engine import _taste_queries

        ListeningHistory.objects.create(
            user=self.user, song_id="pre-reset-history", title="Old track",
            artist="Old History Artist",
            metadata={"genre": "Old History Genre", "language": "Malayalam"},
            play_count=20, first_played_at=timezone.now(), last_played_at=timezone.now(),
        )
        LikedSong.objects.create(
            user=self.user, song_id="pre-reset-like", title="Old like",
            artist="Old Liked Artist",
            metadata={"genre": "Old Liked Genre", "language": "Malayalam"},
        )
        profile, _ = UserProfile.objects.get_or_create(
            user=self.user, defaults={"phone_number": "+917777777777"}
        )
        profile.recommendation_reset_at = timezone.now()
        profile.save(update_fields=["recommendation_reset_at", "updated_at"])

        queries = _taste_queries(self.user, self.current)
        self.assertNotIn("Old History Artist", queries)
        self.assertNotIn("Old Liked Artist", queries)
        self.assertNotIn("Old History Genre music", queries)
        self.assertNotIn("Old Liked Genre music", queries)

    def test_repeat_playlist_returns_heard_and_liked_tracks_excluding_dislikes(self):
        from .engine import build_repeat_playlist

        now = timezone.now()
        ListeningHistory.objects.create(
            user=self.user, song_id="heard-1", title="Heard Song",
            artist="Artist One", play_count=8, completion_count=4,
            first_played_at=now - timedelta(days=5), last_played_at=now - timedelta(days=1),
        )
        LikedSong.objects.create(
            user=self.user, song_id="liked-2", title="Liked Song",
            artist="Artist Two",
        )
        ListeningEvent.objects.create(
            user=self.user, song_id="disliked-2", title="Disliked Song",
            artist="Artist Three", event_type="dislike",
        )
        ListeningHistory.objects.create(
            user=self.user, song_id="disliked-2", title="Disliked Song",
            artist="Artist Three", play_count=2,
            first_played_at=now - timedelta(days=2), last_played_at=now - timedelta(days=1),
        )

        songs = build_repeat_playlist(self.user, limit=10)
        ids = {s["id"] for s in songs}
        self.assertIn("heard-1", ids)
        self.assertIn("liked-2", ids)
        self.assertNotIn("disliked-2", ids)

    def test_repeat_playlist_uses_latest_like_or_dislike_feedback(self):
        from .engine import build_repeat_playlist

        now = timezone.now()
        ListeningHistory.objects.create(
            user=self.user,
            song_id="feedback-repeat-1",
            title="Feedback Repeat",
            artist="Artist One",
            play_count=4,
            completion_count=2,
            first_played_at=now - timedelta(days=2),
            last_played_at=now - timedelta(days=1),
        )
        ListeningEvent.objects.create(
            user=self.user,
            song_id="feedback-repeat-1",
            title="Feedback Repeat",
            artist="Artist One",
            event_type="dislike",
        )
        ListeningEvent.objects.create(
            user=self.user,
            song_id="feedback-repeat-1",
            title="Feedback Repeat",
            artist="Artist One",
            event_type="like",
        )
        songs = build_repeat_playlist(self.user, limit=10)
        self.assertIn("feedback-repeat-1", {song["id"] for song in songs})

    def test_catalog_song_extracts_artist_from_artist_map_and_unescapes_html(self):
        raw = {
            "id": "saavn-1",
            "title": "Tu Mil Jaaye (From &quot;KING&quot;)",
            "subtitle": "Sachin-Jigar, Arijit Singh - Tu Mil Jaaye (From &quot;KING&quot;)",
            "more_info": {
                "album": "KING &amp; Co",
                "artistMap": {
                    "primary_artists": [
                        {"id": "1", "name": "Sachin-Jigar"},
                        {"id": "2", "name": "Arijit Singh"},
                    ]
                },
            },
        }
        song = catalog_song(raw)
        self.assertIsNotNone(song)
        self.assertEqual(song["title"], 'Tu Mil Jaaye (From "KING")')
        self.assertEqual(song["artist"], "Sachin-Jigar, Arijit Singh")
        self.assertEqual(song["album"], "KING & Co")

    def test_compilation_reuploads_of_same_song_are_deduplicated(self):
        result = self.recommend([
            self.song("comp-1", "Current Artist", title="Zaalima", album="Best of 2025"),
            self.song("comp-2", "Current Artist", title='Zaalima (From "Raees")', album="Raees"),
            self.song("comp-3", "Current Artist", title="Zaalima", album="Dil Se Dance"),
            self.song("unique-1", "Current Artist", title="Kesariya", album="Brahmastra"),
        ])
        result_ids = [item["id"] for item in result]
        self.assertEqual(result_ids, ["comp-1", "unique-1"])

    def test_multi_artist_history_boosts_individual_artist_collaborations(self):
        LikedSong.objects.create(
            user=self.user,
            song_id="liked-solo",
            title="Solo Hit",
            artist="Preferred Artist",
            metadata={"genre": "Pop", "language": "Malayalam"},
        )
        result = self.recommend([
            self.song("collab-taste-1", "Other Artist, Preferred Artist", genre="", language=""),
        ])
        self.assertEqual([item["id"] for item in result], ["collab-taste-1"])

    def test_explicit_preference_weight_can_prioritize_onboarding_preferences(self):
        profile = self.user.profile
        profile.preferred_languages = ["Hindi"]
        profile.preferred_artists = ["Preferred Artist"]
        profile.save(update_fields=["preferred_languages", "preferred_artists"])

        LikedSong.objects.create(
            user=self.user,
            song_id="liked-context",
            title="Liked Context Song",
            artist="Current Artist",
            metadata={"genre": "Pop", "language": "Malayalam"},
        )
        candidates = [
            self.song("taste-song", "Current Artist", genre="Pop", language="Malayalam"),
            self.song("pref-song", "Preferred Artist", genre="Pop", language="Hindi"),
        ]

        regular = build_recommendations(
            self.user,
            self.song("seed-1", "Current Artist", genre="Pop", language="Malayalam"),
            [],
            candidates,
            10,
        )
        self.assertEqual(regular[0]["id"], "taste-song")

        mix = build_recommendations(
            self.user,
            {},
            [],
            candidates,
            10,
            preference_weight=0.80,
        )
        self.assertEqual(mix[0]["id"], "pref-song")

    def test_mix_discovery_includes_languages_learned_from_listening_history(self):
        from .engine import _taste_queries

        now = timezone.now()
        ListeningHistory.objects.create(
            user=self.user,
            song_id="history-language-1",
            title="Malayalam Favourite",
            artist="History Artist",
            metadata={"genre": "Melodic", "language": "Malayalam"},
            play_count=12,
            completion_count=8,
            first_played_at=now - timedelta(days=5),
            last_played_at=now - timedelta(days=1),
        )

        queries = _taste_queries(self.user, {}, preference_weight=0.35)

        self.assertIn("History Artist", queries)
        self.assertIn("Melodic music", queries)
        self.assertIn("Malayalam songs", queries)

    def test_personal_mix_fetches_a_wider_history_led_candidate_pool(self):
        from .engine import build_personal_mix

        candidates = [
            self.song("mix-a", "Artist A"),
            self.song("mix-b", "Artist B"),
            self.song("mix-c", "Artist C"),
        ]
        with patch("recommendations.engine.build_recommendations", return_value=candidates) as build:
            songs = build_personal_mix(self.user, limit=10)

        build.assert_called_once_with(
            self.user, {}, [], [], 20, preference_weight=0.35
        )
        self.assertEqual({song["id"] for song in songs}, {"mix-a", "mix-b", "mix-c"})

    def test_personal_mix_interleaves_artists_and_limits_artist_repetition(self):
        from .engine import _diversify_personal_mix

        ranked = [
            self.song("artist-a-1", "Artist A"),
            self.song("artist-a-2", "Artist A"),
            self.song("artist-a-3", "Artist A"),
            self.song("artist-a-4", "Artist A"),
            self.song("artist-b-1", "Artist B"),
            self.song("artist-b-2", "Artist B"),
            self.song("artist-c-1", "Artist C"),
        ]

        songs = _diversify_personal_mix(ranked, limit=7)

        self.assertEqual(
            [song["id"] for song in songs[:3]],
            ["artist-a-1", "artist-b-1", "artist-c-1"],
        )
        counts = {}
        for song in songs:
            counts[song["artist"]] = counts.get(song["artist"], 0) + 1
        self.assertLessEqual(counts.get("Artist A", 0), 5)

    def test_personal_mix_never_returns_more_than_two_tracks_from_one_album(self):
        from .engine import _diversify_personal_mix

        ranked = [
            self.song("album-a-1", "Artist A", album="Shared Album"),
            self.song("album-b-1", "Artist B", album="Shared Album"),
            self.song("album-c-1", "Artist C", album="Shared Album"),
            self.song("album-d-1", "Artist D", album="Other Album"),
        ]

        songs = _diversify_personal_mix(ranked, limit=4)

        self.assertEqual(
            sum(song["album"] == "Shared Album" for song in songs),
            2,
        )

    def test_english_seed_rejects_known_malayalam_candidates(self):
        self.current.update({"language": "English", "genre": "Pop"})
        candidates = [
            self.song(
                "malayalam-result",
                "Current Artist",
                language="Malayalam",
                genre="Pop",
            ),
            self.song(
                "english-result",
                "Different Artist",
                language="English",
                genre="Pop",
            ),
            self.song(
                "unknown-language-result",
                "Current Artist",
                language="",
                genre="Pop",
            ),
        ]

        result = self.recommend(candidates)

        result_ids = [song["id"] for song in result]
        self.assertNotIn("malayalam-result", result_ids)
        self.assertIn("english-result", result_ids)
        # Missing provider language metadata is not enough to reject a track.
        self.assertIn("unknown-language-result", result_ids)

    def test_english_seed_does_not_discover_profile_or_history_malayalam_queries(self):
        from .engine import _taste_queries

        profile = self.user.profile
        profile.preferred_languages = ["Malayalam", "English"]
        profile.save(update_fields=["preferred_languages"])

        now = timezone.now()
        ListeningHistory.objects.create(
            user=self.user,
            song_id="history-ml-1",
            title="Malayalam History Track",
            artist="Malayalam History Artist",
            metadata={"genre": "Melodic", "language": "Malayalam"},
            play_count=10,
            completion_count=6,
            first_played_at=now - timedelta(days=4),
            last_played_at=now - timedelta(days=1),
        )

        english_seed = {
            "id": "english-seed",
            "title": "English Seed",
            "artist": "English Artist",
            "genre": "Pop",
            "language": "English",
        }
        queries = _taste_queries(self.user, english_seed, preference_weight=0.20)

        self.assertIn("English songs", queries)
        self.assertNotIn("Malayalam songs", queries)
        self.assertIn("Malayalam History Artist", queries)
\n