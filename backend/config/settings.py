import os
from datetime import timedelta
from urllib.parse import urlsplit
from pathlib import Path
import dj_database_url
from dotenv import load_dotenv

BASE_DIR=Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR/'.env')
SECRET_KEY=os.getenv('SECRET_KEY','dev-only-secret-key')
DEBUG=os.getenv('DEBUG','False').lower()=='true'
# Optional dedicated Flutter Web player URL. Leave unset to retain the legacy Django player during rollout.
LOOPIN_WEB_PLAYER_URL=os.getenv('LOOPIN_WEB_PLAYER_URL','').strip()
ALLOWED_HOSTS=[h.strip() for h in os.getenv('ALLOWED_HOSTS','localhost,127.0.0.1').split(',') if h.strip()]
if 'loopin-api-xuaf.onrender.com' not in ALLOWED_HOSTS:
    ALLOWED_HOSTS.append('loopin-api-xuaf.onrender.com')
CSRF_TRUSTED_ORIGINS=[x.strip() for x in os.getenv('CSRF_TRUSTED_ORIGINS','').split(',') if x.strip()]
if 'https://loopin-api-xuaf.onrender.com' not in CSRF_TRUSTED_ORIGINS:
    CSRF_TRUSTED_ORIGINS.append('https://loopin-api-xuaf.onrender.com')
INSTALLED_APPS=['django.contrib.admin','django.contrib.auth','django.contrib.contenttypes','django.contrib.sessions','django.contrib.messages','django.contrib.staticfiles','django.contrib.humanize','corsheaders','rest_framework','rest_framework_simplejwt','channels','accounts','catalog','listening','recommendations','playlists','realtime','monitoring']
MIDDLEWARE=['corsheaders.middleware.CorsMiddleware','django.middleware.security.SecurityMiddleware','monitoring.middleware.UsageMonitoringMiddleware','config.middleware.JSONGZipMiddleware','whitenoise.middleware.WhiteNoiseMiddleware','django.contrib.sessions.middleware.SessionMiddleware','django.middleware.common.CommonMiddleware','django.middleware.csrf.CsrfViewMiddleware','django.contrib.auth.middleware.AuthenticationMiddleware','django.contrib.messages.middleware.MessageMiddleware','django.middleware.clickjacking.XFrameOptionsMiddleware']
ROOT_URLCONF='config.urls'; WSGI_APPLICATION='config.wsgi.application'; ASGI_APPLICATION='config.asgi.application'
TEMPLATES=[{'BACKEND':'django.template.backends.django.DjangoTemplates','DIRS':[BASE_DIR/'templates'],'APP_DIRS':True,'OPTIONS':{'context_processors':['django.template.context_processors.request','django.contrib.auth.context_processors.auth','django.contrib.messages.context_processors.messages']}}]
# Django persistent connections are unsafe for ASGI workloads: each concurrent request can
# retain its own connection and exhaust the small Render Postgres connection allowance.
# Open and close a connection per request; use an external pooler if pooling is needed later.
DATABASES={'default':dj_database_url.config(default=os.getenv('DATABASE_URL',f'sqlite:///{BASE_DIR / "db.sqlite3"}'),conn_max_age=0,conn_health_checks=True,ssl_require=not DEBUG)}
AUTH_PASSWORD_VALIDATORS=[{'NAME':'django.contrib.auth.password_validation.UserAttributeSimilarityValidator'},{'NAME':'django.contrib.auth.password_validation.MinimumLengthValidator'},{'NAME':'django.contrib.auth.password_validation.CommonPasswordValidator'},{'NAME':'django.contrib.auth.password_validation.NumericPasswordValidator'}]
LANGUAGE_CODE='en-us'; TIME_ZONE='Asia/Kolkata'; USE_I18N=True; USE_TZ=True
STATIC_URL='static/'; STATIC_ROOT=BASE_DIR/'staticfiles'; STATICFILES_DIRS=[BASE_DIR/'static']; MEDIA_URL='/media/'; MEDIA_ROOT=Path(os.getenv('MEDIA_ROOT',BASE_DIR/'media')); DEFAULT_AUTO_FIELD='django.db.models.BigAutoField'
REST_FRAMEWORK={'DEFAULT_AUTHENTICATION_CLASSES':('rest_framework_simplejwt.authentication.JWTAuthentication',),'DEFAULT_PERMISSION_CLASSES':('rest_framework.permissions.IsAuthenticated',),'DEFAULT_RENDERER_CLASSES':('rest_framework.renderers.JSONRenderer',)}
SIMPLE_JWT={
    'ACCESS_TOKEN_LIFETIME': timedelta(days=30),
    'REFRESH_TOKEN_LIFETIME': timedelta(days=30),
}
CORS_ALLOWED_ORIGINS=[x.strip() for x in os.getenv('CORS_ALLOWED_ORIGINS','').split(',') if x.strip()]
CORS_ALLOW_ALL_ORIGINS = True
CORS_ALLOW_CREDENTIALS = True
if LOOPIN_WEB_PLAYER_URL:
    player_url = urlsplit(LOOPIN_WEB_PLAYER_URL)
    player_origin = f'{player_url.scheme}://{player_url.netloc}'
    if player_url.scheme in {'https', 'http'} and player_url.netloc and player_origin not in CORS_ALLOWED_ORIGINS:
        CORS_ALLOWED_ORIGINS.append(player_origin)
REDIS_URL = os.getenv("REDIS_URL", "").strip()
if REDIS_URL:
    CHANNEL_LAYERS = {"default": {"BACKEND": "channels_redis.core.RedisChannelLayer", "CONFIG": {"hosts": [REDIS_URL]}}}
else:
    # Single Render instance fallback. Set REDIS_URL before scaling to multiple instances.
    CHANNEL_LAYERS = {"default": {"BACKEND": "channels.layers.InMemoryChannelLayer"}}
EMAIL_BACKEND=os.getenv('EMAIL_BACKEND','django.core.mail.backends.smtp.EmailBackend'); EMAIL_HOST=os.getenv('EMAIL_HOST',''); EMAIL_PORT=int(os.getenv('EMAIL_PORT','587')); EMAIL_USE_TLS=os.getenv('EMAIL_USE_TLS','True').lower()=='true'; EMAIL_HOST_USER=os.getenv('EMAIL_HOST_USER',''); EMAIL_HOST_PASSWORD=os.getenv('EMAIL_HOST_PASSWORD',''); DEFAULT_FROM_EMAIL=os.getenv('DEFAULT_FROM_EMAIL',EMAIL_HOST_USER or 'noreply@loopin.app')

LOGGING = {"version": 1, "disable_existing_loggers": False, "handlers": {"console": {"class": "logging.StreamHandler"}}, "loggers": {"loopin.usage": {"handlers": ["console"], "level": "INFO", "propagate": False}, "loopin.external": {"handlers": ["console"], "level": "INFO", "propagate": False}}}

REST_FRAMEWORK.setdefault("DEFAULT_THROTTLE_RATES", {})
REST_FRAMEWORK["DEFAULT_THROTTLE_RATES"]["user"] = "120/hour"

MONITORING_SLOW_REQUEST_MS = int(os.getenv('MONITORING_SLOW_REQUEST_MS', '500'))
MONITORING_CRITICAL_REQUEST_MS = int(os.getenv('MONITORING_CRITICAL_REQUEST_MS', '1500'))
MONITORING_SLOW_QUERY_MS = int(os.getenv('MONITORING_SLOW_QUERY_MS', '100'))
MONITORING_TELEMETRY_RETENTION_DAYS = int(os.getenv('MONITORING_TELEMETRY_RETENTION_DAYS', '90'))
