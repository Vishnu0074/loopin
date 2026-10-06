from django.urls import path
from .views import AdminServicesView,HealthView,PublicConfigView
urlpatterns=[path('health/',HealthView.as_view(),name='health'),path('config/',PublicConfigView.as_view(),name='config'),path('admin/services/',AdminServicesView.as_view(),name='admin-services')]
