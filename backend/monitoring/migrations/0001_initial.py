from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    initial = True
    dependencies = [migrations.swappable_dependency(settings.AUTH_USER_MODEL)]
    operations = [
        migrations.CreateModel(
            name="TelemetryBatch",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("session_id", models.CharField(db_index=True, max_length=64)),
                ("platform", models.CharField(db_index=True, max_length=16)),
                ("app_version", models.CharField(db_index=True, max_length=32)),
                ("period_start", models.DateTimeField()),
                ("period_end", models.DateTimeField()),
                ("metrics", models.JSONField(default=dict)),
                ("screens", models.JSONField(default=list)),
                ("playback", models.JSONField(default=dict)),
                ("created_at", models.DateTimeField(auto_now_add=True, db_index=True)),
                ("user", models.ForeignKey(blank=True, null=True, on_delete=django.db.models.deletion.SET_NULL, related_name="monitoring_batches", to=settings.AUTH_USER_MODEL)),
            ],
            options={"ordering": ["-created_at"]},
        ),
        migrations.AddIndex(model_name="telemetrybatch", index=models.Index(fields=["created_at", "platform"], name="mon_batch_date_platform")),
        migrations.AddIndex(model_name="telemetrybatch", index=models.Index(fields=["created_at", "app_version"], name="mon_batch_date_version")),
    ]
