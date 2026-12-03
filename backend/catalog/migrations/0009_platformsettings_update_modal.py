from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("catalog", "0008_update_installation_help_text"),
    ]

    operations = [
        migrations.AddField(
            model_name="platformsettings",
            name="update_available",
            field=models.BooleanField(
                default=False,
                help_text="Enable to show the update available modal when the app restarts.",
            ),
        ),
        migrations.AddField(
            model_name="platformsettings",
            name="update_title",
            field=models.CharField(
                blank=True,
                default="",
                help_text="Headline shown in the app update modal.",
                max_length=120,
            ),
        ),
        migrations.AddField(
            model_name="platformsettings",
            name="update_short_description",
            field=models.CharField(
                blank=True,
                default="",
                help_text="Short summary shown in the app update modal.",
                max_length=255,
            ),
        ),
        migrations.AddField(
            model_name="platformsettings",
            name="update_detailed_description",
            field=models.TextField(
                blank=True,
                default="",
                help_text="Detailed changelog or release notes shown in the app update modal.",
            ),
        ),
    ]
