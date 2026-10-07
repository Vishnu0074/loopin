from django.db import migrations


IDE_URL = 'https://github.com/Vishnu0074/Loopin_Dir/releases/download/IDE/loopin-vscode-0.1.0.vsix'


def seed_installation(apps, schema_editor):
    PlatformSettings = apps.get_model('catalog', 'PlatformSettings')
    row = PlatformSettings.objects.order_by('pk').first()
    if row is None:
        PlatformSettings.objects.create(ide_url=IDE_URL)
    elif not row.ide_url:
        row.ide_url = IDE_URL
        row.save(update_fields=['ide_url'])


class Migration(migrations.Migration):
    dependencies = [('catalog', '0003_installationsettings')]
    operations = [migrations.RunPython(seed_installation, migrations.RunPython.noop)]
