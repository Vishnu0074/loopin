from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [('catalog', '0002_platformsettings')]

    operations = [migrations.AddField(
        model_name='platformsettings',
        name='apk_file',
        field=models.FileField(blank=True, help_text='Optional APK uploaded through Django admin.', null=True, upload_to='loopin/install/'),
    ), migrations.AddField(
        model_name='platformsettings',
        name='apk_url',
        field=models.URLField(blank=True, help_text='Use this for a hosted APK URL when no file is uploaded.'),
    ), migrations.AddField(
        model_name='platformsettings',
        name='ide_url',
        field=models.URLField(blank=True, default='https://github.com/Vishnu0074/Loopin_Dir/releases/download/IDE/loopin-vscode-0.1.0.vsix'),
    )]
