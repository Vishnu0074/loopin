from django.conf import settings
from django.shortcuts import redirect, render

def home(request):
    return render(request, 'loopin/home.html')

def downloads(request):
    return render(request, 'loopin/downloads.html')

def player(request):
    player_url = getattr(settings, 'LOOPIN_WEB_PLAYER_URL', '')
    if player_url:
        return redirect(player_url)
    return render(request, 'loopin/player.html')
def queue(request): return render(request, 'loopin/queue.html')
def lyrics(request): return render(request, 'loopin/lyrics.html')
def login(request): return render(request, 'loopin/login.html')
def register(request): return render(request, 'loopin/register.html')
def profile(request): return render(request, 'loopin/profile.html')
