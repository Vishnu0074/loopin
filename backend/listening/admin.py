from datetime import timedelta
from html import escape

from django.contrib import admin
from django.db.models import Count, Sum
from django.http import HttpResponse
from django.urls import path, reverse
from django.utils import timezone

from .models import AudioSettings, LikedSong, ListeningEvent, ListeningHistory


class ListeningUserFilter(admin.SimpleListFilter):
    title = "user"
    parameter_name = "listening_user"

    def lookups(self, request, model_admin):
        rows = model_admin.get_queryset(request).order_by(
            "user__email"
        ).values_list("user_id", "user__email").distinct()[:200]
        return [(str(pk), email or f"User {pk}") for pk, email in rows]

    def queryset(self, request, queryset):
        return queryset.filter(user_id=self.value()) if self.value() else queryset


class ListeningArtistFilter(admin.SimpleListFilter):
    title = "artist"
    parameter_name = "artist"

    def lookups(self, request, model_admin):
        rows = model_admin.get_queryset(request).exclude(
            artist=""
        ).order_by("artist").values_list("artist", flat=True).distinct()[:200]
        return [(artist, artist) for artist in rows]

    def queryset(self, request, queryset):
        return queryset.filter(artist=self.value()) if self.value() else queryset


@admin.register(LikedSong)
class LikedSongAdmin(admin.ModelAdmin):
    list_display = ("title", "artist", "album", "user", "liked_at")
    search_fields = ("title", "artist", "album", "song_id", "user__email")
    list_filter = ("liked_at",)


@admin.register(ListeningEvent)
class ListeningEventAdmin(admin.ModelAdmin):
    list_display = ("event_type", "title", "artist", "user", "created_at")
    search_fields = ("title", "artist", "album", "song_id", "user__email")
    list_filter = ("event_type", "created_at", ListeningUserFilter, ListeningArtistFilter)
    date_hierarchy = "created_at"


@admin.register(AudioSettings)
class AudioSettingsAdmin(admin.ModelAdmin):
    list_display = ("user", "quality", "mono", "equalizer_enabled", "updated_at")
    list_filter = ("quality", "mono", "equalizer_enabled")


@admin.register(ListeningHistory)
class ListeningHistoryAdmin(admin.ModelAdmin):
    list_display = (
        "title", "artist", "album", "user", "play_count",
        "completion_count", "skip_count", "last_played_at",
    )
    search_fields = ("title", "artist", "album", "song_id", "user__email")
    list_filter = (ListeningUserFilter, ListeningArtistFilter, "last_played_at")
    date_hierarchy = "last_played_at"

    def get_urls(self):
        custom = [
            path(
                "analytics/",
                self.admin_site.admin_view(self.analytics_view),
                name="listening_listeninghistory_analytics",
            ),
        ]
        return custom + super().get_urls()

    def analytics_view(self, request):
        history = self.get_queryset(request)
        events = ListeningEvent.objects.exclude(album__iexact="Top Trending Love Songs")
        since = timezone.now() - timedelta(days=13)
        recent = history.filter(last_played_at__gte=since)
        total_plays = history.aggregate(value=Sum("play_count"))["value"] or 0
        listeners = history.values("user_id").distinct().count()
        tracks = history.values("song_id").distinct().count()
        seconds = events.filter(event_type="progress").aggregate(
            value=Sum("position_seconds")
        )["value"] or 0
        artists = list(
            history.exclude(artist="").values("artist")
            .annotate(plays=Sum("play_count")).order_by("-plays")[:8]
        )
        days = list(
            recent.values("last_played_at__date")
            .annotate(plays=Sum("play_count")).order_by("last_played_at__date")
        )
        types = list(
            events.values("event_type").annotate(total=Count("id")).order_by("-total")
        )

        def rows(items, left, right):
            return "".join(
                f"<tr><td>{escape(str(item[left]))}</td><td>{escape(str(item[right]))}</td></tr>"
                for item in items
            ) or '<tr><td colspan="2">No data available</td></tr>'

        cards = [
            ("Total plays", total_plays),
            ("Unique listeners", listeners),
            ("Unique tracks", tracks),
            ("Recorded listening hours", round(seconds / 3600, 1)),
        ]
        card_html = "".join(
            f'<div class="module" style="padding:18px;min-width:150px;flex:1"><div>{label}</div><h1>{value}</h1></div>'
            for label, value in cards
        )
        html = f"""
        <!doctype html><html><head><meta charset="utf-8"><title>Listening analytics</title>
        <style>
        body{{font:14px system-ui,sans-serif;margin:28px;background:#f8f8f8;color:#222}}
        .cards{{display:flex;flex-wrap:wrap;gap:14px;margin:20px 0}}
        .module{{background:white;border:1px solid #ddd;border-radius:8px}}
        h1{{font-size:28px;margin:8px 0 0}} h2{{font-size:18px}}
        .columns{{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:16px}}
        table{{width:100%;border-collapse:collapse;background:white}}td,th{{padding:10px;border-bottom:1px solid #eee;text-align:left}}
        a{{color:#417690}} .panel{{padding:16px;margin:14px 0}}
        </style></head><body>
        <p><a href="{reverse('admin:index')}">Admin home</a> / <a href="{reverse('admin:listening_listeninghistory_changelist')}">Song history</a></p>
        <h1>Listening analytics</h1><div class="cards">{card_html}</div>
        <div class="columns">
          <section class="module panel"><h2>Top artists</h2><table><tr><th>Artist</th><th>Plays</th></tr>{rows(artists, 'artist', 'plays')}</table></section>
          <section class="module panel"><h2>Event distribution</h2><table><tr><th>Event</th><th>Count</th></tr>{rows(types, 'event_type', 'total')}</table></section>
        </div>
        <section class="module panel"><h2>Daily plays · Last 14 days</h2><table><tr><th>Date</th><th>Plays</th></tr>{rows(days, 'last_played_at__date', 'plays')}</table></section>
        </body></html>
        """
        return HttpResponse(html)
