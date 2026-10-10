from django.test import SimpleTestCase, override_settings


class FlutterWebPlayerRedirectTests(SimpleTestCase):
    @override_settings(LOOPIN_WEB_PLAYER_URL="https://app.loopin.example")
    def test_player_route_redirects_to_configured_flutter_web_app(self):
        response = self.client.get("/player/")

        self.assertRedirects(
            response,
            "https://app.loopin.example",
            fetch_redirect_response=False,
        )

    @override_settings(LOOPIN_WEB_PLAYER_URL="")
    def test_player_route_keeps_legacy_django_player_when_unconfigured(self):
        response = self.client.get("/player/")

        self.assertEqual(response.status_code, 200)
        self.assertContains(response, "Now")
