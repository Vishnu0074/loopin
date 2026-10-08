from django.conf import settings
from django.conf.urls.static import static
from django.contrib import admin
from django.urls import include,path
from rest_framework_simplejwt.views import TokenRefreshView
from .views import home, player, queue, lyrics, login, register, profile

urlpatterns=[path('player/',player,name='player'),path('queue/',queue,name='queue'),path('lyrics/',lyrics,name='lyrics'),path('login/',login,name='login'),path('register/',register,name='register'),path('profile/',profile,name='profile'),path('',home,name='home'),path('admin/',admin.site.urls),path('api/auth/',include('accounts.urls')),path('api/auth/token/refresh/',TokenRefreshView.as_view()),path('api/catalog/',include('catalog.urls')),path('api/listening/',include('listening.urls')),path('api/recommendations/',include('recommendations.urls')),path('api/playlists/',include('playlists.urls'))]

# Render serves the app through Daphne, so Django's development-only static helper
# does not expose MEDIA_URL in production. Installation files are intentionally
# public and are also served through the tracked API download endpoint.
from django.urls import path as django_path
from django.views.static import serve as media_serve

urlpatterns += [
    django_path('media/<path:path>', media_serve, {'document_root': settings.MEDIA_ROOT}),
]
