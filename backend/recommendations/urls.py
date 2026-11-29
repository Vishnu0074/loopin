from django.urls import path
from .views import (
    DiscoverView,
    NextSongView,
    PersonalMixView,
    RecommendationView,
    RepeatPlaylistView,
)

urlpatterns = [
    path('discover/', DiscoverView.as_view()),
    path('', RecommendationView.as_view()),
    path('rank/', RecommendationView.as_view()),
    path('next/', NextSongView.as_view()),
    path('mix/', PersonalMixView.as_view()),
    path('repeat/', RepeatPlaylistView.as_view()),
]
