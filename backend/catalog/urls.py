from django.urls import path
from .views import AdminServicesView, HealthView, InstallationConfigView, InstallationDownloadView, PublicConfigView
from .music_api import MusicSearchView, MusicStreamView
urlpatterns=[path('health/',HealthView.as_view(),name='health'),path('config/',PublicConfigView.as_view(),name='config'),path('installation/',InstallationConfigView.as_view(),name='installation'),path('installation/download/<str:kind>/',InstallationDownloadView.as_view(),name='installation-download'),path('admin/services/',AdminServicesView.as_view(),name='admin-services'),path('music/search/',MusicSearchView.as_view(),name='music-search'),path('music/stream/<str:song_id>/',MusicStreamView.as_view(),name='music-stream')]
