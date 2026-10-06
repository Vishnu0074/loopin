from django.db import models
class ServiceControl(models.Model):
    key=models.CharField(max_length=80,unique=True); label=models.CharField(max_length=120); enabled=models.BooleanField(default=True); message=models.CharField(max_length=255,blank=True); updated_at=models.DateTimeField(auto_now=True)
    class Meta: ordering=('key',)
    def __str__(self): return f'{self.label}: {"ON" if self.enabled else "OFF"}'

class PlatformSettings(models.Model):
    max_users = models.PositiveIntegerField(default=0, help_text='0 means unlimited')
    updated_at = models.DateTimeField(auto_now=True)
    def __str__(self): return f'Max users: {self.max_users or "Unlimited"}'
