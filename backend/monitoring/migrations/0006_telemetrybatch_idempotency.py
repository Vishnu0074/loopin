from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("monitoring", "0005_requestaggregate_stream_duration")]
    operations = [
        migrations.AddConstraint(
            model_name="telemetrybatch",
            constraint=models.UniqueConstraint(fields=("session_id", "period_start", "period_end"), name="uniq_mon_session_period"),
        ),
    ]
