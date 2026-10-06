from django.db import migrations, models
class Migration(migrations.Migration):
    dependencies = [('catalog', '0001_initial')]
    operations = [migrations.CreateModel(name='PlatformSettings', fields=[
        ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
        ('max_users', models.PositiveIntegerField(default=0, help_text='0 means unlimited')),
        ('updated_at', models.DateTimeField(auto_now=True)),
    ])]
