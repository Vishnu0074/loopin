from django.urls import path
from .views import AdminUserLimitView,AdminUsersView,LoginView,MeView,RegisterView,UserDataControlsView,MusicPreferencesView
urlpatterns=[path('preferences/',MusicPreferencesView.as_view()),path('admin/users/',AdminUsersView.as_view()),path('admin/user-limit/',AdminUserLimitView.as_view()),path('register/',RegisterView.as_view()),path('login/',LoginView.as_view()),path('token/',LoginView.as_view()),path('me/',MeView.as_view()),path('data/',UserDataControlsView.as_view())]
