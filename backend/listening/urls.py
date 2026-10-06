from django.urls import path
from .views import AdminLikedSongsView, AdminListeningView, AudioSettingsView, EventView, HistoryView, LikesView
from .playlist_views import PlaylistDetailView, PlaylistListView, PlaylistReorderView, PlaylistSongsView, PlaylistSourcesView, ListeningStatsView
urlpatterns = [
    path('events/', EventView.as_view()), path('likes/', LikesView.as_view()), path('settings/audio/', AudioSettingsView.as_view()),
    path('history/', HistoryView.as_view()), path('admin/likes/', AdminLikedSongsView.as_view()), path('admin/listening/', AdminListeningView.as_view()),
    path('playlists/', PlaylistListView.as_view()), path('playlists/<int:pk>/', PlaylistDetailView.as_view()), path('playlists/<int:pk>/songs/', PlaylistSongsView.as_view()),
    path('playlists/<int:pk>/reorder/', PlaylistReorderView.as_view()), path('playlists/sources/', PlaylistSourcesView.as_view()), path('stats/', ListeningStatsView.as_view()),
]
