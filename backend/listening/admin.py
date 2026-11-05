from django.contrib import admin
from .models import AudioSettings, LikedSong, ListeningEvent, ListeningHistory

@admin.register(LikedSong)
class LikedSongAdmin(admin.ModelAdmin):
    list_display = ('title', 'artist', 'album', 'user', 'liked_at')
    search_fields = ('title', 'artist', 'album', 'song_id', 'user__email')
    list_filter = ('liked_at',)

@admin.register(ListeningEvent)
class ListeningEventAdmin(admin.ModelAdmin):
    list_display = ('event_type', 'title', 'artist', 'user', 'created_at')
    search_fields = ('title', 'artist', 'album', 'song_id', 'user__email')
    list_filter = ('event_type', 'created_at')

@admin.register(AudioSettings)
class AudioSettingsAdmin(admin.ModelAdmin):
    list_display = ('user', 'quality', 'mono', 'equalizer_enabled', 'updated_at')
    list_filter = ('quality', 'mono', 'equalizer_enabled')


@admin.register(ListeningHistory)
class ListeningHistoryAdmin(admin.ModelAdmin):
    list_display = ('title', 'artist', 'user', 'play_count', 'last_played_at')
    search_fields = ('title', 'artist', 'album', 'song_id', 'user__email')
    list_filter = ('last_played_at',)
