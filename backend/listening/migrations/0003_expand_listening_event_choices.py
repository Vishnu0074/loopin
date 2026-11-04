from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("listening", "0002_likedsong"),
    ]

    operations = [
        migrations.AlterField(
            model_name="listeningevent",
            name="event_type",
            field=models.CharField(
                choices=[
                    ("play", "Play"),
                    ("complete", "Complete"),
                    ("skip", "Skip"),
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
