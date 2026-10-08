from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [('catalog', '0005_download_counts')]

    operations = [
        migrations.CreateModel(
            name='InstallationDownload',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('kind', models.CharField(choices=[('apk', 'APK'), ('ide', 'VS Code extension')], max_length=10)),
                ('fingerprint', models.CharField(max_length=64)),
                ('target', models.CharField(max_length=64)),
                ('downloaded_on', models.DateField()),
                ('created_at', models.DateTimeField(auto_now_add=True)),
            ],
            options={
                'constraints': [
                    models.UniqueConstraint(fields=('kind', 'fingerprint', 'target', 'downloaded_on'), name='unique_install_download'),
                ],
            },
        ),
    ]
