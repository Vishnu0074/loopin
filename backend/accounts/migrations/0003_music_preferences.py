from django.db import migrations, models

class Migration(migrations.Migration):
    dependencies = [('accounts', '0002_recommendation_reset_at')]
    operations = [
        migrations.AddField(model_name='userprofile', name='preferred_languages', field=models.JSONField(blank=True, default=list)),
        migrations.AddField(model_name='userprofile', name='preferred_artists', field=models.JSONField(blank=True, default=list)),
        migrations.AddField(model_name='userprofile', name='onboarding_completed', field=models.BooleanField(default=False)),
    ]
