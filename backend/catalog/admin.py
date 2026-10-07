from django.contrib import admin
from .models import PlatformSettings, ServiceControl


@admin.register(ServiceControl)
class ServiceControlAdmin(admin.ModelAdmin):
    list_display=('key','label','enabled','updated_at'); list_editable=('enabled',); search_fields=('key','label')


@admin.register(PlatformSettings)
class PlatformSettingsAdmin(admin.ModelAdmin):
    list_display=('__str__','apk_file','apk_url','ide_url','updated_at')
    fieldsets=(
        ('Installation downloads', {'fields': ('apk_file','apk_url','ide_url')}),
        ('Existing platform controls', {'fields': ('max_users',)}),
    )

    def has_add_permission(self, request):
        return not PlatformSettings.objects.exists() and super().has_add_permission(request)
