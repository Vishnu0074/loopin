from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("monitoring", "0004_requestaggregate_cache_status")]
    operations = [
        migrations.AddField(
            model_name="requestaggregate",
            name="stream_duration_ms",
            field=models.FloatField(default=0),
        ),
    ]
