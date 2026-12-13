from django.urls import path
from .views import AdminServicesView, AppUpdateView, HealthView, InstallationConfigView, InstallationDownloadView, PublicConfigView
urlpatterns=[path('health/',HealthView.as_view(),name='health'),path('config/',PublicConfigView.as_view(),name='config'),path('app-update/',AppUpdateView.as_view(),name='app-update'),path('installation/',InstallationConfigView.as_view(),name='installation'),path('installation/download/<str:kind>/',InstallationDownloadView.as_view(),name='installation-download'),path('admin/services/',AdminServicesView.as_view(),name='admin-services')]
