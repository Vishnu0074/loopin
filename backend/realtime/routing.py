from django.urls import re_path

from .consumers import PlayerConsumer
from .room_consumer import ListenTogetherConsumer

websocket_urlpatterns = [
    re_path(r"^ws/player/$", PlayerConsumer.as_asgi()),
    re_path(r"^ws/listen-together/(?P<code>[A-Za-z0-9]{6})/$", ListenTogetherConsumer.as_asgi()),
]
