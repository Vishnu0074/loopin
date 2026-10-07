from django.urls import path
from .lyrics_view import LyricsView
from .views import AdminLikedSongsView, AdminListeningView, AudioSettingsView, EventView, HistoryView, LikesView, LyricsView, StatsView

urlpatterns = [
    path('events/', EventView.as_view()),
    path('likes/', LikesView.as_view()),
    path('lyrics/', LyricsView.as_view()),
    path('settings/audio/', AudioSettingsView.as_view()),
    path('history/', HistoryView.as_view()),
    path('stats/', StatsView.as_view()),
    path('admin/likes/', AdminLikedSongsView.as_view()),
    path('admin/listening/', AdminListeningView.as_view()),
]
