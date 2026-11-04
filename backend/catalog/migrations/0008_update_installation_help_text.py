from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("catalog", "0007_reset_installation_download_counts"),
    ]

    operations = [
        migrations.AlterModelOptions(
            name="servicecontrol",
            options={"ordering": ("key",)},
        ),
        migrations.AlterField(
            model_name="platformsettings",
            name="ide_url",
            field=models.URLField(
                blank=True,
                default="https://github.com/Vishnu0074/Loopin_Dir/releases/download/IDE/loopin-vscode-0.1.0.vsix",
                help_text="Hosted APK URL used when no APK file is uploaded.",
            ),
        ),
    ]
