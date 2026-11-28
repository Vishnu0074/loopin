from django.urls import path
from .views import DiscoverView, NextSongView, RecommendationView

urlpatterns = [
    path('discover/', DiscoverView.as_view()),
    path('', RecommendationView.as_view()),
    path('rank/', RecommendationView.as_view()),
    path('next/', NextSongView.as_view()),
]
