from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from catalog.views import service_map
from .engine import build_recommendations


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
        "recommendations": recommendations,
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
        request.data._mutable = True if hasattr(request.data, '_mutable') else None
        return _recommendation_response(request)


class RecommendationView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        return _recommendation_response(request)


class NextSongView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        return _recommendation_response(request)
