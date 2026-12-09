from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("monitoring", "0002_requestaggregate")]
    operations = [
        migrations.AddField(
            model_name="requestaggregate",
            name="max_response_bytes",
            field=models.PositiveBigIntegerField(default=0),
        ),
    ]
