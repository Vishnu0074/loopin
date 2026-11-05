from django.db import migrations, models

class Migration(migrations.Migration):
    dependencies = [('listening', '0004_aggregate_listening_history')]
    operations = [
        migrations.AddField(model_name='likedsong', name='metadata', field=models.JSONField(blank=True, default=dict)),
        migrations.AddField(model_name='listeninghistory', name='completion_count', field=models.PositiveIntegerField(default=0)),
        migrations.AddField(model_name='listeninghistory', name='skip_count', field=models.PositiveIntegerField(default=0)),
    ]
