from django.urls import path
from .views import AdminServicesView, HealthView, InstallationConfigView, PublicConfigView
urlpatterns=[path('health/',HealthView.as_view(),name='health'),path('config/',PublicConfigView.as_view(),name='config'),path('installation/',InstallationConfigView.as_view(),name='installation'),path('admin/services/',AdminServicesView.as_view(),name='admin-services')]
