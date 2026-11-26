import mimetypes

from django.contrib import admin
from django.http import FileResponse, Http404
from django.urls import path, reverse
from django.utils.html import format_html

from .models import QAReport, QAScreenshot
from .views import qa_storage


class QAScreenshotInline(admin.TabularInline):
    model = QAScreenshot
    extra = 0
    fields = ("preview", "original_name", "size_bytes", "captured_at", "uploaded_at")
    readonly_fields = fields
    can_delete = False
    show_change_link = True

    def preview(self, obj):
        if not obj or not obj.pk:
            return "—"
        url = reverse("admin:qa_reports_qascreenshot_preview", args=[obj.pk])
        return format_html('<a href="{}" target="_blank"><img src="{}" style="width:110px;height:76px;object-fit:cover;border-radius:8px" /></a>', url, url)
    preview.short_description = "Preview"


@admin.register(QAReport)
class QAReportAdmin(admin.ModelAdmin):
    list_display = ("report_id", "contributor", "created_at", "screenshot_total", "has_log")
    list_filter = ("created_at",)
    search_fields = ("report_id", "session_id", "contributor__username", "contributor__email")
    readonly_fields = ("report_id", "session_id", "contributor", "created_at", "metadata", "diagnostic_log_path", "manifest_path")
    inlines = (QAScreenshotInline,)
    date_hierarchy = "created_at"

    def has_add_permission(self, request):
        return False

    def has_delete_permission(self, request, obj=None):
        return False

    def get_queryset(self, request):
        from django.db.models import Count
        return super().get_queryset(request).annotate(screenshot_count=Count("screenshots"))

    def screenshot_total(self, obj):
        return obj.screenshot_count
    screenshot_total.short_description = "Screenshots"

    def has_log(self, obj):
        return bool(obj.diagnostic_log_path)
    has_log.boolean = True
    has_log.short_description = "Diagnostic log"


@admin.register(QAScreenshot)
class QAScreenshotAdmin(admin.ModelAdmin):
    list_display = ("preview", "original_name", "report", "contributor", "size_bytes", "captured_at", "uploaded_at")
    list_filter = ("uploaded_at", "content_type")
    search_fields = ("original_name", "report__report_id", "report__session_id", "report__contributor__username")
    readonly_fields = ("preview", "report", "original_name", "storage_path", "content_type", "size_bytes", "captured_at", "uploaded_at")
    date_hierarchy = "uploaded_at"

    def has_add_permission(self, request):
        return False

    def has_delete_permission(self, request, obj=None):
        return False

    def get_queryset(self, request):
        return super().get_queryset(request).select_related("report", "report__contributor")

    def get_urls(self):
        return [path("<int:object_id>/preview/", self.admin_site.admin_view(self.preview_view), name="qa_reports_qascreenshot_preview")] + super().get_urls()

    def preview(self, obj):
        if not obj or not obj.pk:
            return "—"
        url = reverse("admin:qa_reports_qascreenshot_preview", args=[obj.pk])
        return format_html('<a href="{}" target="_blank"><img src="{}" style="width:110px;height:76px;object-fit:cover;border-radius:8px" /></a>', url, url)
    preview.short_description = "Screenshot"

    def contributor(self, obj):
        return obj.report.contributor
    contributor.short_description = "Contributor"

    def preview_view(self, request, object_id):
        try:
            screenshot = QAScreenshot.objects.select_related("report").get(pk=object_id)
        except QAScreenshot.DoesNotExist:
            raise Http404("Screenshot record not found")
        try:
            file_handle = qa_storage().open(screenshot.storage_path, "rb")
        except (OSError, ValueError, FileNotFoundError):
            raise Http404("Screenshot file is missing from QA storage. Configure durable object storage and re-upload this screenshot.")
        content_type = screenshot.content_type or mimetypes.guess_type(screenshot.original_name)[0] or "application/octet-stream"
        return FileResponse(file_handle, content_type=content_type, filename=screenshot.original_name)
