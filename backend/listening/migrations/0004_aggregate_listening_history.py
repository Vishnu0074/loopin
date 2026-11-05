from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion
from django.db.models import Count, Min, Max


def aggregate_existing_plays(apps, schema_editor):
    Event = apps.get_model('listening', 'ListeningEvent')
    History = apps.get_model('listening', 'ListeningHistory')
    database = schema_editor.connection.alias

    groups = (
        Event.objects.using(database)
        .filter(event_type='play')
        .values('user_id', 'song_id')
        .annotate(
            play_count=Count('id'),
            first_played_at=Min('created_at'),
            last_played_at=Max('created_at'),
        )
    )

    for group in groups.iterator():
        latest = (
            Event.objects.using(database)
            .filter(
                user_id=group['user_id'],
                song_id=group['song_id'],
                event_type='play',
            )
            .order_by('-created_at')
            .first()
        )
        metadata = latest.metadata if latest and isinstance(latest.metadata, dict) else {}
        History.objects.using(database).update_or_create(
            user_id=group['user_id'],
            song_id=group['song_id'],
            defaults={
                'title': latest.title if latest else '',
                'artist': latest.artist if latest else '',
                'album': latest.album if latest else '',
                'image_url': metadata.get('image_url', ''),
                'metadata': metadata,
                'play_count': group['play_count'],
                'first_played_at': group['first_played_at'],
                'last_played_at': group['last_played_at'],
            },
        )

    # Individual play rows are now represented by one aggregate row.
    Event.objects.using(database).filter(event_type='play').delete()


class Migration(migrations.Migration):
    dependencies = [
        ('listening', '0003_expand_listening_event_choices'),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.CreateModel(
            name='ListeningHistory',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('song_id', models.CharField(max_length=128)),
                ('title', models.CharField(blank=True, max_length=255)),
                ('artist', models.CharField(blank=True, max_length=255)),
                ('album', models.CharField(blank=True, max_length=255)),
                ('image_url', models.URLField(blank=True, max_length=1000)),
                ('metadata', models.JSONField(blank=True, default=dict)),
                ('play_count', models.PositiveIntegerField(default=0)),
                ('first_played_at', models.DateTimeField()),
                ('last_played_at', models.DateTimeField()),
                ('user', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='listening_history', to=settings.AUTH_USER_MODEL)),
            ],
            options={
                'ordering': ['-last_played_at'],
            },
        ),
        migrations.AddConstraint(
            model_name='listeninghistory',
            constraint=models.UniqueConstraint(fields=('user', 'song_id'), name='unique_user_listening_history_song'),
        ),
        migrations.AddIndex(
            model_name='listeninghistory',
            index=models.Index(fields=['user', '-last_played_at'], name='history_user_last_played_idx'),
        ),
        migrations.AddIndex(
            model_name='listeninghistory',
            index=models.Index(fields=['song_id'], name='history_song_id_idx'),
        ),
        migrations.RunPython(aggregate_existing_plays, migrations.RunPython.noop),
    ]
