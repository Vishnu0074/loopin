from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("listening", "0005_recommendation_taste_signals")]

    operations = [
        migrations.AddField(
            model_name="listeninghistory",
            name="early_skip_count",
            field=models.PositiveIntegerField(default=0),
        ),
        migrations.AddField(
            model_name="listeninghistory",
            name="late_skip_count",
            field=models.PositiveIntegerField(default=0),
        ),
    ]
