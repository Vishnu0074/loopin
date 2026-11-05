from rest_framework import serializers
from .models import AudioSettings, LikedSong, ListeningEvent, ListeningHistory

class ListeningEventSerializer(serializers.ModelSerializer):
    class Meta:
        model = ListeningEvent
        fields = '__all__'
        read_only_fields = ('id', 'user', 'created_at')

class LikedSongSerializer(serializers.ModelSerializer):
    class Meta:
        model = LikedSong
        fields = ('id', 'song_id', 'title', 'artist', 'album', 'image_url', 'metadata', 'liked_at')
        read_only_fields = ('id', 'liked_at')

class AudioSettingsSerializer(serializers.ModelSerializer):
    class Meta:
        model = AudioSettings
        fields = ('quality', 'balance', 'mono', 'equalizer_enabled', 'equalizer_bands', 'updated_at')
        read_only_fields = ('updated_at',)


class ListeningHistorySerializer(serializers.ModelSerializer):
    class Meta:
        model = ListeningHistory
        fields = ('song_id', 'title', 'artist', 'album', 'image_url', 'metadata', 'play_count', 'completion_count', 'skip_count', 'first_played_at', 'last_played_at')
        read_only_fields = fields
