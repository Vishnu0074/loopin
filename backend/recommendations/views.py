from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from catalog.views import service_map
from .engine import build_personal_mix, build_recommendations, build_repeat_playlist


def _recommendation_response(request):
    service = service_map().get("recommendations")
    if service is not None and not service.enabled:
        return Response({"recommendations": [], "queue": [], "disabled": True})

    current = request.data.get("current") or {}
    queue = request.data.get("queue", [])
    candidates = request.data.get("candidates", [])
    try:
        limit = max(1, min(int(request.data.get("limit", 30)), 50))
    except (TypeError, ValueError):
        limit = 30

    recommendations = build_recommendations(
        request.user,
        current,
        queue,
        candidates,
        limit,
    )
    return Response({
        # `queue` is the canonical key consumed by Flutter. Returning the same
        # full song list again under `recommendations` nearly doubles egress.
        "queue": recommendations,
        "count": len(recommendations),
        "requested": limit,
        "has_more": len(recommendations) >= limit,
        "source": "backend_personalized",
    })


class DiscoverView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        # An empty seed asks the engine to build a feed from the listener's
        # aggregate taste signals rather than from one currently playing song.
        return _recommendation_response(request)


class RecommendationView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        return _recommendation_response(request)


class NextSongView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        return _recommendation_response(request)


class PersonalMixView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        service = service_map().get("recommendations")
        if service is not None and not service.enabled:
            return Response({"recommendations": [], "queue": [], "disabled": True})
        try:
            limit = max(1, min(int(request.data.get("limit", 25)), 50))
        except (TypeError, ValueError):
            limit = 25
        songs = build_personal_mix(request.user, limit=limit)
        return Response({
            "queue": songs,
            "count": len(songs),
            "source": "loopin_mix",
        })


class RepeatPlaylistView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        service = service_map().get("recommendations")
        if service is not None and not service.enabled:
            return Response({"recommendations": [], "queue": [], "disabled": True})
        try:
            limit = max(1, min(int(request.data.get("limit", 25)), 50))
        except (TypeError, ValueError):
            limit = 25
        songs = build_repeat_playlist(request.user, limit=limit)
        return Response({
            "recommendations": songs,
            "queue": songs,
            "count": len(songs),
            "source": "loopin_repeat",
        })
