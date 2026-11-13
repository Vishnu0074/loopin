import secrets
import string

from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from .models import ListenTogetherRoom


def _room_payload(room, user):
    return {
        "code": room.code,
        "host": room.host.get_full_name() or room.host.username,
        "is_host": room.host_id == user.pk,
        "is_active": room.is_active,
        "state": room.state or {},
        "suggestions": room.suggestions or [],
    }


class ListenTogetherCreateView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        alphabet = string.ascii_uppercase + string.digits
        for _ in range(8):
            code = "".join(secrets.choice(alphabet) for _ in range(6))
            if not ListenTogetherRoom.objects.filter(code=code, is_active=True).exists():
                room = ListenTogetherRoom.objects.create(
                    code=code,
                    host=request.user,
                    state={
                        "track": None, "position_ms": 0, "duration_ms": 0,
                        "playing": False, "queue": [], "current_index": 0,
                        "revision": 0, "server_time_ms": 0,
                    },
                )
                return Response(_room_payload(room, request.user), status=status.HTTP_201_CREATED)
        return Response({"detail": "Could not allocate a room code. Try again."}, status=status.HTTP_503_SERVICE_UNAVAILABLE)


class ListenTogetherRoomView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, code):
        room = ListenTogetherRoom.objects.filter(code=code.upper(), is_active=True).select_related("host").first()
        if room is None:
            return Response({"detail": "Room not found or already closed."}, status=status.HTTP_404_NOT_FOUND)
        return Response(_room_payload(room, request.user))

    def delete(self, request, code):
        room = ListenTogetherRoom.objects.filter(code=code.upper(), is_active=True).first()
        if room is None:
            return Response({"detail": "Room not found."}, status=status.HTTP_404_NOT_FOUND)
        if room.host_id != request.user.pk:
            return Response({"detail": "Only the host can end this room."}, status=status.HTTP_403_FORBIDDEN)
        room.is_active = False
        room.save(update_fields=["is_active", "updated_at"])
        return Response({"ok": True})
