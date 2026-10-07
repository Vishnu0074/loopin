from django.urls import path
from .views import PlaylistDetailView, PlaylistListView, PlaylistReorderView, PlaylistSongView, PlaylistSourcesView

urlpatterns = [
    path('', PlaylistListView.as_view()),
    path('<int:playlist_id>/', PlaylistDetailView.as_view()),
    path('<int:playlist_id>/songs/', PlaylistSongView.as_view()),
    path('<int:playlist_id>/reorder/', PlaylistReorderView.as_view()),
    path('sources/', PlaylistSourcesView.as_view()),
]
