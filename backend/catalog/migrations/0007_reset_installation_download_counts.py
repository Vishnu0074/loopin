from django.db import migrations


def reset_counts(apps, schema_editor):
    PlatformSettings = apps.get_model('catalog', 'PlatformSettings')
    PlatformSettings.objects.update(apk_downloads=0, ide_downloads=0)


class Migration(migrations.Migration):
    dependencies = [('catalog', '0006_download_validation')]
    operations = [migrations.RunPython(reset_counts, migrations.RunPython.noop)]
