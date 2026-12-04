from django.conf import settings
from django.db import models


class ListeningEvent(models.Model):
    EVENT_CHOICES = [
        ('play', 'Play'), ('played', 'Played'), ('complete', 'Complete'), ('skip', 'Skip'), ('progress', 'Progress'),
        ('like', 'Like'), ('dislike', 'Dislike'), ('search', 'Search'), ('queue_add', 'Queue add'),
        ('queue_generate', 'Queue generate'), ('recommendation', 'Recommendation'),
    ]
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='listening_events')
    song_id = models.CharField(max_length=128)
    title = models.CharField(max_length=255, blank=True)
    artist = models.CharField(max_length=255, blank=True)
    album = models.CharField(max_length=255, blank=True)
    event_type = models.CharField(max_length=20, choices=EVENT_CHOICES)
    position_seconds = models.FloatField(default=0)
    duration_seconds = models.FloatField(default=0)
    metadata = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        indexes = [
            models.Index(fields=['user', 'created_at']),
            models.Index(fields=['user', 'event_type']),
            models.Index(fields=['song_id']),
        ]


class LikedSong(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='liked_songs')
    song_id = models.CharField(max_length=128)
    title = models.CharField(max_length=255)
    artist = models.CharField(max_length=255, blank=True)
    album = models.CharField(max_length=255, blank=True)
    image_url = models.URLField(max_length=1000, blank=True)
    metadata = models.JSONField(default=dict, blank=True)
    liked_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=['user', 'song_id'], name='unique_user_liked_song'),
        ]
        ordering = ['-liked_at']


class AudioSettings(models.Model):
    QUALITY_CHOICES = [('auto', 'Auto'), ('96', '96 kbps'), ('160', '160 kbps'), ('320', '320 kbps')]
    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='audio_settings')
    quality = models.CharField(max_length=8, choices=QUALITY_CHOICES, default='auto')
    balance = models.FloatField(default=0)
    mono = models.BooleanField(default=False)
    equalizer_enabled = models.BooleanField(default=False)
    equalizer_bands = models.JSONField(default=dict, blank=True)
    updated_at = models.DateTimeField(auto_now=True)


class ListeningHistory(models.Model):
    """One aggregate listening record per user and track."""
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='listening_history')
    song_id = models.CharField(max_length=128)
    title = models.CharField(max_length=255, blank=True)
    artist = models.CharField(max_length=255, blank=True)
    album = models.CharField(max_length=255, blank=True)
    image_url = models.URLField(max_length=1000, blank=True)
    metadata = models.JSONField(default=dict, blank=True)
    play_count = models.PositiveIntegerField(default=0)
    completion_count = models.PositiveIntegerField(default=0)
    skip_count = models.PositiveIntegerField(default=0)
    early_skip_count = models.PositiveIntegerField(default=0)
    late_skip_count = models.PositiveIntegerField(default=0)
    first_played_at = models.DateTimeField()
    last_played_at = models.DateTimeField()

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=['user', 'song_id'], name='unique_user_listening_history_song'),
        ]
        indexes = [
            models.Index(fields=['user', '-last_played_at'], name='history_user_last_played_idx'),
            models.Index(fields=['song_id'], name='history_song_id_idx'),
        ]
        ordering = ['-last_played_at']
