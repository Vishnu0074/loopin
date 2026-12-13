from django.middleware.gzip import GZipMiddleware


class JSONGZipMiddleware(GZipMiddleware):
    """Compress JSON API responses without touching streamed audio or assets."""

    def process_response(self, request, response):
        content_type = response.get("Content-Type", "").split(";", 1)[0].lower()
        if response.streaming or content_type != "application/json":
            return response
        return super().process_response(request, response)
