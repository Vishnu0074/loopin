from django.urls import path

from .views import QAReportAccessView, QAReportUploadView

urlpatterns = [
    path("access/", QAReportAccessView.as_view(), name="qa-report-access"),
    path("upload/", QAReportUploadView.as_view(), name="qa-report-upload"),
]
