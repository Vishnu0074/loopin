from django.urls import path

from .views import QAReportUploadView

urlpatterns = [
    path("upload/", QAReportUploadView.as_view(), name="qa-report-upload"),
]
