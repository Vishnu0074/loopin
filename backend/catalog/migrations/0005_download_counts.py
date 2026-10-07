from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [('catalog', '0004_installation_defaults')]

    operations = [
        migrations.AddField(
            model_name='platformsettings',
            name='apk_downloads',
            field=models.PositiveBigIntegerField(default=0),
        ),
        migrations.AddField(
            model_name='platformsettings',
            name='ide_downloads',
            field=models.PositiveBigIntegerField(default=0),
        ),
    ]
