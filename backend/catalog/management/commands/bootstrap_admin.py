import os

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand, CommandError


class Command(BaseCommand):
    help = 'Create or update the Render-managed Loopin administrator account.'

    def handle(self, *args, **options):
        email = os.getenv('ADMIN_EMAIL', '').strip().lower()
        password = os.getenv('ADMIN_PASSWORD', '')

        if not email or not password:
            raise CommandError('ADMIN_EMAIL and ADMIN_PASSWORD must be configured.')

        User = get_user_model()
        username = email[:150]
        base = username
        counter = 1
        while User.objects.filter(username=username).exclude(email__iexact=email).exists():
            counter += 1
            username = f'{base[:(150 - len(str(counter)))]}{counter}'

        user = User.objects.filter(email__iexact=email).first()
        if user is None:
            user = User(username=username, email=email)

        user.username = username
        user.email = email
        user.is_staff = True
        user.is_superuser = True
        user.is_active = True
        user.set_password(password)
        user.save()

        self.stdout.write(self.style.SUCCESS(f'Administrator ready: {email}'))
