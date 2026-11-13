from django.urls import path
from .views import ListenTogetherCreateView, ListenTogetherRoomView

urlpatterns = [
    path("rooms/", ListenTogetherCreateView.as_view(), name="listen-together-create"),
    path("rooms/<str:code>/", ListenTogetherRoomView.as_view(), name="listen-together-room"),
]
