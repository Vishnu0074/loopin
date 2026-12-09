from django.contrib import admin
from .models import RequestAggregate, TelemetryBatch


@admin.register(TelemetryBatch)
class TelemetryBatchAdmin(admin.ModelAdmin):
    list_display = ("id", "created_at", "user", "platform", "app_version", "session_id")
    list_filter = ("platform", "app_version", "created_at")
    search_fields = ("session_id", "user__username", "user__email")
    readonly_fields = ("created_at",)
    date_hierarchy = "created_at"
    def has_add_permission(self, request): return False
    def has_change_permission(self, request, obj=None): return False
    def has_delete_permission(self, request, obj=None): return False


@admin.register(RequestAggregate)
class RequestAggregateAdmin(admin.ModelAdmin):
    list_display = ("bucket_started_at", "endpoint", "method", "platform", "status_code", "request_count", "response_bytes", "total_duration_ms")
    list_filter = ("platform", "method", "status_code", "stream_mode")
    search_fields = ("endpoint", "app_version")
    date_hierarchy = "bucket_started_at"
    readonly_fields = tuple(field.name for field in RequestAggregate._meta.fields)
    def has_add_permission(self, request): return False
    def has_change_permission(self, request, obj=None): return False
    def has_delete_permission(self, request, obj=None): return False
