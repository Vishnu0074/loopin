FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PORT=8000 \
    DJANGO_SETTINGS_MODULE=config.settings \
    MEDIA_ROOT=/tmp/loopin-media

WORKDIR /app
COPY requirements.txt /app/requirements.txt
RUN python -m pip install --upgrade pip && pip install -r /app/requirements.txt
COPY . /app

# Build immutable static assets only. No database connection or migrations.
RUN SECRET_KEY=cloudflare-build-only-secret DEBUG=False python manage.py collectstatic --noinput && \
    mkdir -p /tmp/loopin-media && \
    useradd --create-home --uid 10001 loopin && \
    chown -R loopin:loopin /app /tmp/loopin-media

USER loopin
EXPOSE 8000
CMD ["daphne", "-b", "0.0.0.0", "-p", "8000", "config.asgi:application"]
