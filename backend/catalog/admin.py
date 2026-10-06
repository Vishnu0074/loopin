from django.contrib import admin
from .models import ServiceControl
@admin.register(ServiceControl)
class ServiceControlAdmin(admin.ModelAdmin):
    list_display=('key','label','enabled','updated_at'); list_editable=('enabled',); search_fields=('key','label')
