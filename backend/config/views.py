from django.shortcuts import render

def home(request):
    return render(request, 'loopin/home.html')

def player(request): return render(request, 'loopin/player.html')
def queue(request): return render(request, 'loopin/queue.html')
def lyrics(request): return render(request, 'loopin/lyrics.html')
def login(request): return render(request, 'loopin/login.html')
def register(request): return render(request, 'loopin/register.html')
def profile(request): return render(request, 'loopin/profile.html')
