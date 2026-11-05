from django.db import migrations, models


def backfill_liked_metadata(apps, schema_editor):
    LikedSong = apps.get_model('listening', 'LikedSong')
    ListeningHistory = apps.get_model('listening', 'ListeningHistory')
    database = schema_editor.connection.alias
    for liked in LikedSong.objects.using(database).all().iterator():
        history = ListeningHistory.objects.using(database).filter(
            user_id=liked.user_id, song_id=liked.song_id
        ).first()
        metadata = dict(history.metadata) if history and isinstance(history.metadata, dict) else {}
        metadata['liked'] = True
        if liked.image_url:
            metadata['image_url'] = liked.image_url
        LikedSong.objects.using(database).filter(pk=liked.pk).update(metadata=metadata)
        if history:
            merged = dict(history.metadata) if isinstance(history.metadata, dict) else {}
            merged['liked'] = True
            ListeningHistory.objects.using(database).filter(pk=history.pk).update(metadata=merged)


class Migration(migrations.Migration):
    dependencies = [('listening', '0004_aggregate_listening_history')]
    operations = [
        migrations.AddField(
            model_name='likedsong',
            name='metadata',
            field=models.JSONField(blank=True, default=dict),
        ),
        migrations.AddField(
            model_name='listeninghistory',
            name='completion_count',
            field=models.PositiveIntegerField(default=0),
        ),
        migrations.AddField(
            model_name='listeninghistory',
            name='skip_count',
            field=models.PositiveIntegerField(default=0),
        ),
        migrations.RunPython(backfill_liked_metadata, migrations.RunPython.noop),
    ]
