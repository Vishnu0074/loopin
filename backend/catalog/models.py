from django.db import models


class ServiceControl(models.Model):
    key=models.CharField(max_length=80,unique=True); label=models.CharField(max_length=120); enabled=models.BooleanField(default=True); message=models.CharField(max_length=255,blank=True); updated_at=models.DateTimeField(auto_now=True)
    class Meta: ordering=('key',)
    def __str__(self): return f'{self.label}: {"ON" if self.enabled else "OFF"}'


class PlatformSettings(models.Model):
    max_users = models.PositiveIntegerField(default=0, help_text='0 means unlimited')
    apk_file = models.FileField(upload_to='loopin/install/', blank=True, null=True, help_text='Optional APK uploaded through Django admin.')
    apk_url = models.URLField(blank=True, help_text='Hosted APK URL used when no APK file is uploaded.')
    ide_url = models.URLField(default='https://github.com/Vishnu0074/Loopin_Dir/releases/download/IDE/loopin-vscode-0.1.0.vsix', blank=True)
    apk_downloads = models.PositiveBigIntegerField(default=0)
    ide_downloads = models.PositiveBigIntegerField(default=0)
    update_available = models.BooleanField(
        default=False,
        help_text='Enable to show the update available modal when the app restarts.',
    )
    update_version = models.CharField(
        max_length=40,
        blank=True,
        default='',
        help_text='Latest app version (e.g. 1.0.1+2). Modal shows only if installed version is older.',
    )
    update_title = models.CharField(
        max_length=120,
        blank=True,
        default='',
        help_text='Headline shown in the app update modal.',
    )
    update_short_description = models.CharField(
        max_length=255,
        blank=True,
        default='',
        help_text='Short summary shown in the app update modal.',
    )
    update_detailed_description = models.TextField(
        blank=True,
        default='',
        help_text='Detailed changelog or release notes shown in the app update modal.',
    )
    updated_at = models.DateTimeField(auto_now=True)
    def __str__(self): return f'Max users: {self.max_users or "Unlimited"}'


class InstallationDownload(models.Model):
    KIND_CHOICES = (('apk', 'APK'), ('ide', 'VS Code extension'))
    kind = models.CharField(max_length=10, choices=KIND_CHOICES)
    fingerprint = models.CharField(max_length=64)
    target = models.CharField(max_length=64)
    downloaded_on = models.DateField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        constraints = [models.UniqueConstraint(fields=('kind', 'fingerprint', 'target', 'downloaded_on'), name='unique_install_download')]

    def __str__(self): return f'{self.kind} download on {self.downloaded_on}'
