from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("catalog", "0009_platformsettings_update_modal"),
    ]

    operations = [
        migrations.AddField(
            model_name="platformsettings",
            name="update_version",
            field=models.CharField(
                blank=True,
                default="",
                help_text="Latest app version (e.g. 1.0.1+2). Modal shows only if installed version is older.",
                max_length=40,
            ),
        ),
    ]
