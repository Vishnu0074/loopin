import os
from django.core.management.base import BaseCommand
from django.contrib.auth import get_user_model
class Command(BaseCommand):
    help='Create or update the configured Loopin admin account when credentials are supplied.'
    def handle(self,*args,**options):
        email=os.getenv('ADMIN_EMAIL','').strip().lower(); password=os.getenv('ADMIN_PASSWORD','')
        if not email or not password:
            self.stdout.write('ADMIN_EMAIL/ADMIN_PASSWORD not set; skipping admin bootstrap.'); return
        User=get_user_model(); username=email.split('@')[0][:140]; base=username; i=1
        while User.objects.filter(username=username).exclude(email__iexact=email).exists():
            i+=1; username=f'{base[:(150-len(str(i)))]}{i}'
        user=User.objects.filter(email__iexact=email).first()
        if user is None: user=User.objects.create_user(username=username,email=email,password=password)
        else: user.username=username; user.set_password(password); user.save()
        user.is_staff=True; user.is_superuser=True; user.is_active=True; user.save(update_fields=['is_staff','is_superuser','is_active','password','username'])
        self.stdout.write(self.style.SUCCESS('Loopin admin account is ready.'))
