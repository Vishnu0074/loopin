from django.urls import path
from .views import NextSongView, RecommendationView

urlpatterns = [
    path('', RecommendationView.as_view()),
    path('rank/', RecommendationView.as_view()),
    path('next/', NextSongView.as_view()),
]
