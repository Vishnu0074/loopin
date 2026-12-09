import unittest

from youtube_recommendations import (
    choose_seed,
    parse_radio_tracks,
    parse_search_tracks,
)


class YouTubeRecommendationParserTests(unittest.TestCase):
    def test_parse_search_tracks_extracts_song_metadata(self):
        payload = {
            "contents": {
                "musicResponsiveListItemRenderer": {
                    "playlistItemData": {"videoId": "video123"},
                    "flexColumns": [
                        {"musicResponsiveListItemFlexColumnRenderer": {
                            "text": {"runs": [{"text": "Malare"}]}
                        }},
                        {"musicResponsiveListItemFlexColumnRenderer": {
                            "text": {"runs": [{"text": "Vijay Yesudas"}, {"text": " • "}, {"text": "Premam"}]}
                        }},
                    ],
                    "fixedColumns": [
                        {"musicResponsiveListItemFlexColumnRenderer": {
                            "text": {"simpleText": "5:12"}
                        }}
                    ],
                    "thumbnail": {"musicThumbnailRenderer": {"thumbnail": {
                        "thumbnails": [{"url": "https://img.example/small"}, {"url": "https://img.example/large"}]
                    }}},
                }
            }
        }
        songs = parse_search_tracks(payload)
        self.assertEqual(len(songs), 1)
        self.assertEqual(songs[0]["id"], "ytm:video123")
        self.assertEqual(songs[0]["title"], "Malare")
        self.assertEqual(songs[0]["artist"], "Vijay Yesudas")
        self.assertEqual(songs[0]["duration"], 312)
        self.assertEqual(songs[0]["imageUrl"], "https://img.example/large")

    def test_choose_seed_prefers_matching_title_and_artist(self):
        songs = [
            {"id": "ytm:other", "title": "Malare", "artist": "Other Artist"},
            {"id": "ytm:match", "title": "Malare", "artist": "Vijay Yesudas"},
        ]
        chosen = choose_seed(songs, {"title": "Malare", "artist": "Vijay Yesudas"})
        self.assertEqual(chosen["id"], "ytm:match")

    def test_radio_parser_deduplicates_seed_and_tracks(self):
        payload = {
            "playlistPanelVideoRenderer": [
                {"playlistPanelVideoRenderer": {
                    "videoId": "seed",
                    "title": {"runs": [{"text": "Seed"}]},
                }},
                {"playlistPanelVideoRenderer": {
                    "videoId": "next",
                    "title": {"runs": [{"text": "Next song"}]},
                    "longBylineText": {"runs": [{"text": "Artist"}]},
                    "lengthText": {"simpleText": "3:30"},
                    "thumbnail": {"thumbnails": [{"url": "https://img.example/next"}]},
                }},
                {"playlistPanelVideoRenderer": {
                    "videoId": "next",
                    "title": {"runs": [{"text": "Duplicate"}]},
                }},
            ]
        }
        songs = parse_radio_tracks(payload, "seed", 10)
        self.assertEqual(len(songs), 1)
        self.assertEqual(songs[0]["id"], "ytm:next")
        self.assertEqual(songs[0]["duration"], 210)


if __name__ == "__main__":
    unittest.main()
