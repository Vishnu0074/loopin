# Generated for Loopin QA gallery.
import django.conf
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    initial = True

    dependencies = [
        migrations.swappable_dependency(django.conf.settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.CreateModel(
            name="QAReport",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("report_id", models.CharField(db_index=True, max_length=32, unique=True)),
                ("session_id", models.CharField(blank=True, db_index=True, max_length=64)),
                ("created_at", models.DateTimeField(db_index=True)),
                ("metadata", models.JSONField(blank=True, default=dict)),
                ("diagnostic_log_path", models.CharField(blank=True, max_length=512)),
                ("manifest_path", models.CharField(blank=True, max_length=512)),
                ("contributor", models.ForeignKey(blank=True, null=True, on_delete=django.db.models.deletion.SET_NULL, related_name="qa_reports", to=django.conf.settings.AUTH_USER_MODEL)),
            ],
            options={
                "verbose_name": "QA upload",
                "verbose_name_plural": "QA uploads",
                "ordering": ("-created_at",),
            },
        ),
        migrations.CreateModel(
            name="QAScreenshot",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("original_name", models.CharField(max_length=255)),
                ("storage_path", models.CharField(max_length=512)),
                ("content_type", models.CharField(blank=True, max_length=100)),
                ("size_bytes", models.PositiveBigIntegerField(default=0)),
                ("captured_at", models.DateTimeField(blank=True, null=True)),
                ("uploaded_at", models.DateTimeField(auto_now_add=True)),
                ("report", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="screenshots", to="qa_reports.qareport")),
            ],
            options={
                "verbose_name": "QA screenshot",
                "verbose_name_plural": "QA Screenshots",
                "ordering": ("-captured_at", "-uploaded_at"),
            },
        ),
    ]
