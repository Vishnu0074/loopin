from django.conf import settings
from django.contrib import admin
from django.urls import include, path
from django.views.static import serve as media_serve
from rest_framework_simplejwt.views import TokenRefreshView

from .views import home, player, queue, lyrics, login, register, profile, downloads
from monitoring.dashboard import monitoring_dashboard

urlpatterns = [
    path("player/", player, name="player"),
    path("downloads/", downloads, name="downloads"),
    path("queue/", queue, name="queue"),
    path("lyrics/", lyrics, name="lyrics"),
    path("login/", login, name="login"),
    path("register/", register, name="register"),
    path("profile/", profile, name="profile"),
    path("", home, name="home"),
    path("admin/monitoring/", monitoring_dashboard, name="monitoring-dashboard"),
    path("admin/", admin.site.urls),
    path("api/auth/", include("accounts.urls")),
    path("api/auth/token/refresh/", TokenRefreshView.as_view()),
    path("api/catalog/", include("catalog.urls")),
    path("api/listening/", include("listening.urls")),
    path("api/recommendations/", include("recommendations.urls")),
    path("api/playlists/", include("playlists.urls")),
    path("api/listen-together/", include("realtime.urls")),
    path("api/monitoring/", include("monitoring.urls")),
    path("media/<path:path>", media_serve, {"document_root": settings.MEDIA_ROOT}),
]
