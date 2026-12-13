from django.contrib import admin
from .models import PlatformSettings, ServiceControl


@admin.register(ServiceControl)
class ServiceControlAdmin(admin.ModelAdmin):
    list_display=('key','label','enabled','updated_at'); list_editable=('enabled',); search_fields=('key','label')


@admin.register(PlatformSettings)
class PlatformSettingsAdmin(admin.ModelAdmin):
    list_display=('__str__','update_available','update_version','update_title','apk_file','apk_url','ide_url','apk_downloads','ide_downloads','updated_at')
    fieldsets=(
        ('App update notification', {'fields': ('update_available','update_version','update_title','update_short_description','update_detailed_description')}),
        ('Installation downloads', {'fields': ('apk_file','apk_url','ide_url','apk_downloads','ide_downloads')}),
        ('Existing platform controls', {'fields': ('max_users',)}),
    )

    readonly_fields=('apk_downloads','ide_downloads')

    def has_add_permission(self, request):
        return not PlatformSettings.objects.exists() and super().has_add_permission(request)
