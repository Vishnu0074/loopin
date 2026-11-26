from django.conf import settings
from django.db import models


class ListenTogetherRoom(models.Model):
    code = models.CharField(max_length=8, unique=True, db_index=True)
    host = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="listen_together_rooms")
    is_active = models.BooleanField(default=True, db_index=True)
    state = models.JSONField(default=dict, blank=True)
    suggestions = models.JSONField(default=list, blank=True)
    participants = models.JSONField(default=list, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return f"{self.code} ({self.host})"
