from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("monitoring", "0003_requestaggregate_max_response")]
    operations = [
        migrations.AddField(
            model_name="requestaggregate",
            name="cache_status",
            field=models.CharField(default="BYPASS", max_length=12),
        ),
    ]
