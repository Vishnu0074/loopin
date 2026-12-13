#!/usr/bin/env python3
"""Remove the stop action from just_audio_background media controls."""
from pathlib import Path
import os
import sys

VERSION = "0.0.1-beta.17"
CACHE = Path(os.environ.get("PUB_CACHE", Path.home() / ".pub-cache"))
matches = list(
    (CACHE / "hosted" / "pub.dev").glob(f"just_audio_background-{VERSION}")
)
if not matches:
    print(
        f"just_audio_background {VERSION} not found in "
        f"{CACHE}/hosted/pub.dev",
        file=sys.stderr,
    )
    sys.exit(1)

source = matches[0] / "lib" / "just_audio_background.dart"
if not source.is_file():
    raise SystemExit("Unsupported just_audio_background source layout; refusing to patch.")

text = source.read_text()
controls_with_stop = """    final controls = [
      if (hasPrevious) MediaControl.skipToPrevious,
      if (_playing) MediaControl.pause else MediaControl.play,
      MediaControl.stop,
      if (hasNext) MediaControl.skipToNext,
    ];"""
controls_without_stop = """    final controls = [
      if (hasPrevious) MediaControl.skipToPrevious,
      if (_playing) MediaControl.pause else MediaControl.play,
      if (hasNext) MediaControl.skipToNext,
    ];"""
if controls_with_stop in text and text.count(controls_with_stop) == 1:
    source.write_text(text.replace(controls_with_stop, controls_without_stop, 1))
elif controls_without_stop in text and text.count(controls_without_stop) == 1:
    print(f"just_audio_background {VERSION} already has no stop control.")
    sys.exit(0)
else:
    raise SystemExit("Could not locate the expected media controls; refusing to patch.")

print(f"Removed the stop control from just_audio_background {VERSION}.")
