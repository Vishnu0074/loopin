import re

BLOCKED_ALBUM_TITLE = "Top Trending Love Songs"


def is_blocked_album(value):
    normalized = re.sub(r"[^a-z0-9]+", " ", str(value or "").lower()).strip()
    return normalized == "top trending love songs"
