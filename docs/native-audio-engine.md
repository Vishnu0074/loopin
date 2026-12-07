# Native audio engine migration

All work in this document is confined to `feature/native-audio-engine`.

## Stage 1 — native processing primitives

- `LoopinReverbAudioProcessor` performs a low-cost multi-delay reverb on decoded mono/stereo PCM16 or float PCM.
- `LoopinRenderersFactory` injects that processor into a Media3 `DefaultAudioSink`.
- `LoopinCrossfadeCurve` provides equal-power gains, and `LoopinCrossfadeController` applies them to two already-prepared native ExoPlayer instances.

## Integration status

These primitives are not wired into `GlobalAudioService` yet. Loopin currently constructs its player through `just_audio`, which owns its own ExoPlayer/renderers factory. Adding Media3 to the app does not inject a processor into that existing player.

The next step is to create one native playback owner and bridge the existing Dart queue, media controls, position/state events, audio session, and notification metadata to it. Until that migration is complete, production playback remains on the existing `just_audio` path and existing Android session effects. This commit is groundwork, not an active user-facing reverb or crossfade release.

## Integration constraints

- Keep the current player as fallback until native playback passes device tests.
- Maintain exactly one authoritative playback and media-session owner.
- Never run the new native player alongside the existing production player.
- Preserve queue refill, Listen Together ownership, stats, snapshots, lyrics, and notification metadata.
- Cancel a pending fade on pause, seek, queue replacement, or manual track selection.
- Disable audio offload when PCM DSP is enabled because offload bypasses the PCM processing chain.
