from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("monitoring", "0001_initial")]
    operations = [
        migrations.CreateModel(
            name="RequestAggregate",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("bucket_started_at", models.DateTimeField(db_index=True)),
                ("endpoint", models.CharField(db_index=True, max_length=180)),
                ("method", models.CharField(max_length=10)),
                ("platform", models.CharField(db_index=True, default="unknown", max_length=16)),
                ("app_version", models.CharField(blank=True, max_length=32)),
                ("status_code", models.PositiveSmallIntegerField()),
                ("stream_mode", models.CharField(default="normal", max_length=16)),
                ("request_count", models.PositiveIntegerField(default=0)),
                ("request_bytes", models.BigIntegerField(default=0)),
                ("response_bytes", models.BigIntegerField(default=0)),
                ("total_duration_ms", models.FloatField(default=0)),
                ("latency_histogram", models.JSONField(default=list)),
                ("db_query_count", models.BigIntegerField(default=0)),
                ("db_time_ms", models.FloatField(default=0)),
                ("slow_query_count", models.PositiveIntegerField(default=0)),
                ("stream_count", models.PositiveIntegerField(default=0)),
                ("stream_bytes", models.BigIntegerField(default=0)),
                ("range_request_count", models.PositiveIntegerField(default=0)),
                ("interrupted_stream_count", models.PositiveIntegerField(default=0)),
                ("created_at", models.DateTimeField(auto_now_add=True)),
            ],
        ),
        migrations.AddIndex(model_name="requestaggregate", index=models.Index(fields=["bucket_started_at", "endpoint"], name="mon_req_date_endpoint")),
        migrations.AddIndex(model_name="requestaggregate", index=models.Index(fields=["bucket_started_at", "platform"], name="mon_req_date_platform")),
        migrations.AddIndex(model_name="requestaggregate", index=models.Index(fields=["bucket_started_at", "status_code"], name="mon_req_date_status")),
    ]
