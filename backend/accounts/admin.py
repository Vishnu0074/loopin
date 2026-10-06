from django.contrib import admin
from django.contrib.auth.models import User
from django.contrib.auth.admin import UserAdmin
from .models import UserProfile
@admin.register(UserProfile)
class UserProfileAdmin(admin.ModelAdmin):
    list_display=('user','phone_number','created_at'); search_fields=('user__email','user__username','phone_number')
admin.site.unregister(User)
@admin.register(User)
class LoopinUserAdmin(UserAdmin):
    list_display=('username','email','is_staff','is_active','date_joined'); search_fields=('username','email','profile__phone_number')
