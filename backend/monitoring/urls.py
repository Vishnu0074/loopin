from django.urls import path
from .views import (
    MonitoringBandwidthView, MonitoringDatabaseView, MonitoringEndpointsView,
    MonitoringErrorsView, MonitoringExternalServicesView, MonitoringSummaryView,
    TelemetryBatchView,
)

urlpatterns = [
    path("telemetry/batch/", TelemetryBatchView.as_view(), name="monitoring-telemetry-batch"),
    path("summary/", MonitoringSummaryView.as_view(), name="monitoring-summary"),
    path("endpoints/", MonitoringEndpointsView.as_view(), name="monitoring-endpoints"),
    path("bandwidth/", MonitoringBandwidthView.as_view(), name="monitoring-bandwidth"),
    path("errors/", MonitoringErrorsView.as_view(), name="monitoring-errors"),
    path("external-services/", MonitoringExternalServicesView.as_view(), name="monitoring-external-services"),
    path("database/", MonitoringDatabaseView.as_view(), name="monitoring-database"),
]
