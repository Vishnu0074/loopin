from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("listening", "0006_recommendation_lite_skip_signals"),
    ]

    operations = [
        migrations.AlterField(
            model_name="listeningevent",
            name="event_type",
            field=models.CharField(
                choices=[
                    ("play", "Play"),
                    ("played", "Played"),
                    ("complete", "Complete"),
                    ("skip", "Skip"),
                    ("progress", "Progress"),
                    ("like", "Like"),
                    ("dislike", "Dislike"),
                    ("search", "Search"),
                    ("queue_add", "Queue add"),
                    ("queue_generate", "Queue generate"),
                    ("recommendation", "Recommendation"),
                ],
                max_length=20,
            ),
        ),
    ]
