# Loopin Audio DSP Reimplementation Guide

> Research reference: [SimpMusic](https://github.com/maxrave-dev/SimpMusic) and its `core` submodule.  
> Target: Loopin (Flutter/Dart UI, Android Media3/ExoPlayer native audio path, and the existing `just_audio` path).

This document maps SimpMusic's equalizer, delay, reverb and 8D audio implementation, then translates the architecture into an implementation plan for Loopin. It is a technical reimplementation guide, not a source-code transplant. The two projects have different player stacks, and the DSP must be integrated at the decoded-PCM stage rather than copied as Kotlin UI code.

---

## 1. Executive summary

SimpMusic's strongest design decision is that the effect settings and DSP mathematics are shared concepts, while the actual audio processors are implemented separately for each playback backend.

Its effects are:

| Effect | SimpMusic implementation | Main design point |
|---|---|---|
| 10-band EQ | Peaking biquad filters | Consistent frequency centres and Q across platforms; preamp prevents clipping |
| Delay / echo | Feed-forward multi-tap delay | Bounded feedback, capped tap count and gain normalization |
| Reverb | Generated stereo impulse response + convolution | Room presets, predelay, RT60 and damping; no bundled impulse-response assets |
| 8D / spatial orbit | Time-varying binaural head-shadow model | Per-ear high-frequency attenuation and interaural timing; not just hard left/right panning |

Loopin already has a native Android Media3 path and a Schroeder-style reverb processor. The best next step is to evolve that path into a complete, per-player DSP chain. Do not create a second independent audio pipeline solely to make EQ or reverb work: the feature should behave consistently with the main playback path, crossfade, background playback and queue transitions.

**Recommended Loopin processing order:**

```text
Decoded PCM
   │
   ▼
Preamp + 10-band EQ
   │
   ▼
Delay / echo
   │
   ▼
Reverb
   │
   ▼
Track-scoped crossfade filter
   │
   ▼
Sleep fade / master attenuation
   │
   ▼
Playback-speed processor (Sonic)
   │
   ▼
8D spatial processor
   │
   ▼
AudioTrack / output device
```

Keep 8D after the speed processor if its selected orbit period should represent real elapsed time, independent of playback speed. Keep echo and reverb before the track crossfade stage so their tails fade with the track that generated them.

---

## 2. SimpMusic source map

SimpMusic is a Kotlin Multiplatform application. The settings UI and preference state live in the main repository, while the DSP/domain and player-backend implementations live in the `core` submodule.

### 2.1 Settings UI and state

| File | Responsibility | What to inspect |
|---|---|---|
| [`EqualizerSection.kt`](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/EqualizerSection.kt) | Equalizer controls | Interactive EQ curve, band range, preamp, AutoEq selector, reset, apply-on-release behaviour |
| [`EqualizerPresets.kt`](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/EqualizerPresets.kt) | EQ preset data | Ten-band preset curves; preset label is inferred from the active curve |
| [`AudioEffectsSection.kt`](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/AudioEffectsSection.kt) | Reverb, delay and 8D controls | Room presets, wet mix, delay presets, feedback and 8D direction/period |
| [`SettingScreen.kt`](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/SettingScreen.kt) | Settings integration | Feature switches and conditional rendering of each effect section |
| [`SettingsViewModel.kt`](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/viewModel/SettingsViewModel.kt) | State and persistence orchestration | StateFlows, DataStore collectors, setters and preset application |

### 2.2 Shared DSP/domain definitions

These paths are inside the `core` repository, at the submodule commit referenced by the SimpMusic `dev` tree when inspected (`1332ef90bfae2bb2f5ab228371aabfef7daef14f`).

| File | Responsibility |
|---|---|
| [`AudioEffects.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/AudioEffects.kt) | Immutable delay/reverb settings, validated delay taps and reverb preset parameters |
| [`ReverbImpulseResponse.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/ReverbImpulseResponse.kt) | Deterministic stereo impulse-response generator |
| [`EightDEffect.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/EightDEffect.kt) | Orbit configuration and binaural head model |
| [`EightDOrbit.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/EightDOrbit.kt) | Playback-wide orbit clock and pause/resume phase handling |
| [`MediaPlayerInterface.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/mediaservice/player/MediaPlayerInterface.kt) | Backend-independent API for setting EQ, effects and 8D |
| [`AudioEffectsTest.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonTest/kotlin/com/maxrave/domain/data/player/AudioEffectsTest.kt) | Delay ranges, tap math, safe gain and reverb-response invariants |
| [`EightDEffectTest.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonTest/kotlin/com/maxrave/domain/data/player/EightDEffectTest.kt) | Orbit, pause/resume, binaural head-shadow and delay model tests |

### 2.3 Android Media3 processing

| File | Responsibility |
|---|---|
| [`EqualizerAudioProcessor.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/EqualizerAudioProcessor.kt) | Ten peaking biquad bands in a Media3 `AudioProcessor` |
| [`EchoAudioProcessor.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/EchoAudioProcessor.kt) | PCM delay/echo processor |
| [`ConvolutionReverbAudioProcessor.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/ConvolutionReverbAudioProcessor.kt) | Convolution reverb processor and dry/wet alignment |
| [`EightDAudioProcessor.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/EightDAudioProcessor.kt) | Per-sample spatial orbit processor |
| [`CrossfadeExoPlayerAdapter.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/exoplayer/CrossfadeExoPlayerAdapter.kt) | Builds the per-player processor chain and distributes current effect state |
| [`Media3ServiceModule.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/di/Media3ServiceModule.kt) | Media3 service/player construction and audio sink wiring |

### 2.4 Desktop backend

[`MpvEffectGraphs.kt`](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media-jvm/src/main/java/com/simpmusic/media_jvm/mpv/MpvEffectGraphs.kt) builds corresponding FFmpeg/libavfilter graphs. It is useful as a second reference for the intended effect semantics:

- Delay is mapped to FFmpeg `aecho`.
- Reverb uses an `afir` convolution graph and wet/dry `amix`.
- 8D is represented as a time-varying `aeval` graph.

The important lesson is not to put these FFmpeg strings into Loopin's Android implementation. Keep the *parameters and signal semantics* consistent, then implement them with Media3 PCM processors.

---

## 3. How each SimpMusic effect works

### 3.1 Equalizer: ten peaking biquad bands

SimpMusic uses the ten octave-style centres:

```text
31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 Hz
```

Each band is a peaking EQ filter using the Audio EQ Cookbook / Robert Bristow-Johnson biquad equations. The Q value is `1.41`, chosen to match the FFmpeg desktop filter configuration. Each channel has its own filter history.

For a band with centre frequency `f0`, gain `G` dB, sample rate `Fs`, and quality factor `Q`:

```text
A     = 10^(G / 40)
w0    = 2 * PI * f0 / Fs
alpha = sin(w0) / (2 * Q)
a0    = 1 + alpha / A

b0 = (1 + alpha * A) / a0
b1 = (-2 * cos(w0)) / a0
b2 = (1 - alpha * A) / a0
a1 = (-2 * cos(w0)) / a0
a2 = (1 - alpha / A) / a0
```

A direct-form state update is then applied per sample and per channel. The processor rebuilds coefficients only when the curve changes, and bypasses the filter when the curve is flat.

**Headroom is essential.** SimpMusic limits each EQ band to approximately `-12..+12 dB` and has a preamp slider that only cuts, down to `-30 dB`. Its presets calculate preamp from the strongest positive band (`preampDb = -max(0, max(bandsDb))`). This is a simple safety rule; for more aggressive or overlapping filters, measure the combined response and leave additional true-peak headroom.

The 16 kHz band is ignored when it is above the current stream's Nyquist frequency. This avoids meaningless coefficients for low sample-rate streams.

**Loopin recommendation:** add a preamp value and a ten-band list to the settings model. Keep the existing five-band setup as a temporary compatibility layer if necessary, but do not silently reinterpret its five centre frequencies as SimpMusic's bands. Migrate old profiles by interpolating the old gain curve on a logarithmic frequency axis, or preserve the existing five-band mode until a deliberate migration is shipped.

### 3.2 Delay / echo: bounded multi-tap feedback

The shared `DelayEffect` contains:

- `timeMs`: spacing between repeats, clamped to `20..2000 ms`.
- `feedback`: repeat decay, clamped to `0..0.9`.
- `mix`: wet amount, clamped to `0..1`.

SimpMusic calculates a finite set of equally spaced taps. For tap number `k` (starting at one):

```text
 delay[k] = timeMs * k
 decay[k] = mix * feedback^k
```

The tap count is chosen so the tail decays below a configured threshold, then capped at 12 taps. It computes dry input gain as `1 - mix` and reduces output gain when the summed worst-case dry plus wet gains could exceed unity. NaN and out-of-range values are clamped before reaching the processor.

The Android Echo processor runs equivalent delay-line arithmetic over PCM. The desktop FFmpeg implementation translates the same tap values to `aecho`.

**UI presets from SimpMusic:**

| Preset | Time | Feedback | Mix |
|---|---:|---:|---:|
| Slapback | 80 ms | 0.30 | 0.25 |
| Quarter | 400 ms | 0.45 | 0.30 |
| Dub | 600 ms | 0.70 | 0.40 |

For Loopin, start with a much more conservative UI default and expose an advanced section for feedback. A runaway feedback value or unbounded delay allocation can cause severe distortion, memory pressure or effectively endless tails.

### 3.3 Reverb: generated stereo impulse response and convolution

SimpMusic exposes four room presets:

| Preset | RT60 | Pre-delay | Initial damping cutoff |
|---|---:|---:|---:|
| Room | 0.6 s | 5 ms | 6 kHz |
| Hall | 2.2 s | 20 ms | 4.5 kHz |
| Plate | 1.5 s | 0 ms | 9 kHz |
| Cathedral | 4.0 s | 30 ms | 3 kHz |

RT60 is the approximate time for the reverb tail to decay by 60 dB. Pre-delay controls how long before the diffuse tail arrives. Damping progressively removes high frequencies from the tail.

Rather than shipping recorded impulse-response WAV files, SimpMusic synthesizes a deterministic stereo impulse response from a seeded noise generator. The recipe includes:

1. An exponentially decaying noise tail whose envelope reaches roughly -60 dB at RT60.
2. A low-pass filter whose cutoff gets lower as the tail decays, modelling high-frequency absorption.
3. A short pre-delay.
4. A small set of early reflections that establish the room's boundaries.
5. Separate, decorrelated left and right responses.
6. Per-channel unit-energy normalization so longer presets do not become louder merely because their impulse is longer.

Android uses a partitioned convolver per channel. The desktop backend writes the same generated samples to a WAV and runs FFmpeg's `afir` filter. The wet and dry branches are blended using:

```text
output = (1 - mix) * dry + mix * wet
```

This is more computationally expensive than a small comb-delay network, but offers a more convincing and controllable room response. Partitioned convolution also introduces buffering/latency considerations. SimpMusic explicitly queues dry frames until the corresponding wet frames are available, so the two signals remain sample-aligned.

**Loopin's current implementation is different.** `LoopinReverbAudioProcessor.kt` is a low-cost Schroeder-style design with four feedback delay lines (29, 37, 41 and 43 ms), damping state, room-size feedback and stereo ambience widening. It supports PCM16 and PCM float and is a useful light-weight effect, but it is not the same convolution reverb as SimpMusic.

Recommended path:

- Keep the existing Schroeder reverb as a **Light / Low CPU** mode if it is stable and sounds good on low-end devices.
- Add an optional **Studio / Convolution** mode based on a generated impulse response and partitioned convolution, with CPU and latency profiling before enabling it by default.
- Make the four presets data-driven. Do not merely rename a single set of delay-line coefficients as Room/Hall/Plate/Cathedral; each preset should produce meaningfully different decay, predelay and damping behaviour.

### 3.4 8D: orbit plus binaural head-shadow model

SimpMusic's 8D feature is not just a sine-wave pan from left to right. It advances a source azimuth around the listener and models what the head does to each ear's signal:

- The two ears receive separate versions of the stereo signal.
- The far ear has frequency-dependent high-frequency attenuation (head shadow); low frequencies remain much closer to unchanged.
- A small interaural time difference is introduced, up to approximately `0.656 ms` in the model.
- The model is based on the spherical-head approach described by Brown and Duda, *A Structural Model for Binaural Sound Synthesis* (1998).
- The orbit has a selectable direction and a selectable period, rather than an arbitrary “intensity” slider.

Control values from SimpMusic:

```text
Direction: Left → Right | Right → Left
Period:    3.0–30.0 seconds
Step:      0.5 seconds
Default:   10 seconds
Transition/bypass ramp: 50 ms
```

`EightDOrbit` owns one monotonic playback-wide phase. It freezes on pause and resumes from the same angle. It does not restart on every track transition or seek. This avoids the orbit jumping back to the beginning when the queue advances.

**Loopin recommendation:** the existing sine-based balance modulation is a simpler stereo pan, not a binaural implementation. Keep it as a simple “Stereo pan” mode if desired, and build the binaural model as a separate “8D spatial” mode. Do not call a basic balance sweep binaural audio.

---

## 4. Loopin code that already exists

The following files were inspected in the Loopin repository (`Vishnu0074/loopin`, `master`). They are the natural integration points.

| Loopin file | Current responsibility | Recommended change |
|---|---|---|
| [`LoopinNativeAudioEngine.kt`](https://github.com/Vishnu0074/loopin/blob/master/android/app/src/main/kotlin/vishnu/origin/loopin/audio/LoopinNativeAudioEngine.kt) | Creates Media3 ExoPlayer instances, native queue, crossfade and current reverb updates | Make it own an immutable DSP snapshot; create a fresh processor set for every ExoPlayer instance |
| [`LoopinRenderersFactory.kt`](https://github.com/Vishnu0074/loopin/blob/master/android/app/src/main/kotlin/vishnu/origin/loopin/audio/LoopinRenderersFactory.kt) | Currently installs only `LoopinReverbAudioProcessor` | Install the complete ordered DSP processor chain |
| [`LoopinReverbAudioProcessor.kt`](https://github.com/Vishnu0074/loopin/blob/master/android/app/src/main/kotlin/vishnu/origin/loopin/audio/LoopinReverbAudioProcessor.kt) | Current four-line Schroeder-style reverb | Retain as lightweight mode or replace/augment with a convolution implementation |
| [`audio_effects_service.dart`](https://github.com/Vishnu0074/loopin/blob/master/lib/services/audio_effects_service.dart) | MethodChannel bridge for session effects and native reverb settings | Extend the bridge with typed EQ/delay/reverb/8D configuration; surface errors to diagnostics rather than silently hiding every failure |
| [`native_audio_engine_service.dart`](https://github.com/Vishnu0074/loopin/blob/master/lib/services/native_audio_engine_service.dart) | Dart bridge to `com.example.loopin/native_audio` | Add `setEqualizer`, `setAudioEffects`, and `setEightD` (or one atomic `setDspConfig`) |
| [`audio_settings.dart`](https://github.com/Vishnu0074/loopin/blob/master/lib/models/audio_settings.dart) | Current persisted five-band EQ and general audio settings | Add typed preamp, EQ bands, delay, reverb preset/mix and spatial-orbit settings |
| [`audio_service.dart`](https://github.com/Vishnu0074/loopin/blob/master/lib/services/audio_service.dart) | Owns `just_audio`, native-engine switching and existing spatial controls | Centralize effect updates and preserve playback position/state during engine transitions |
| [`audio_settings_page.dart`](https://github.com/Vishnu0074/loopin/blob/master/lib/screens/audio_settings_page.dart) | Existing EQ UI, presets and other audio settings | Extend the same settings surface with curve/slider, room presets, echo and 8D controls |

### Important integration issue: processor instance ownership

The inspected `LoopinNativeAudioEngine` keeps one `LoopinReverbAudioProcessor` field and passes that same processor to every `LoopinRenderersFactory`, including the primary and incoming crossfade player. A Media3 `AudioProcessor` has mutable per-stream state (delay buffers, filter history, convolver history). Reusing one instance in two concurrently rendering sinks can mix the streams' DSP state or violate the processor lifecycle assumptions.

SimpMusic creates a fresh processor instance for each player, while each processor reads a shared, immutable settings snapshot. Loopin should adopt that ownership model:

- One processor instance per ExoPlayer/audio sink.
- One immutable, thread-safe configuration object shared by those processors.
- Each processor has its own ring buffers, biquad history, delay lines and convolution state.
- Updating settings replaces the shared config object; it does not mutate a processor's internal arrays from the Flutter/UI thread.

This is particularly important during crossfade, where outgoing and incoming players process audio simultaneously.

### Another integration issue: just_audio vs native Media3 engine

Loopin currently has a normal `just_audio` route and a native Media3 engine used in some spatial/reverb cases. If effects are only installed in `LoopinRenderersFactory`, they will only run when the native engine is active. Users will otherwise see settings that appear enabled but do not affect the normal playback path.

Choose one of these approaches explicitly:

1. **Preferred for consistent Android DSP:** route Android playback through one Loopin-owned Media3 player engine and remove the split-brain behaviour gradually, while retaining the Flutter-facing `AudioPlayer` service contract.
2. **Alternative:** extend/fork the Android `just_audio` plugin integration so its ExoPlayer `DefaultAudioSink` is built with Loopin's processor chain. This keeps the plugin playback path but requires maintaining the native plugin modification.
3. **Limited fallback:** use Android `AudioEffect` APIs for a subset of features on the `just_audio` session and custom processors only in native mode. This is less consistent across devices and must be labelled as device-dependent.

Do not switch engines just because the user touches an EQ slider. Engine switching should be a deliberate, tested playback-mode decision, not a hidden side effect of a DSP setting.

---

## 5. Proposed Loopin architecture

### 5.1 Configuration model

Use a single immutable configuration structure that represents the complete DSP state. Suggested Kotlin-side shape:

```kotlin
data class LoopinDspConfig(
    val equalizer: EqualizerConfig = EqualizerConfig.FLAT,
    val delay: DelayConfig? = null,
    val reverb: ReverbConfig? = null,
    val spatial: SpatialConfig? = null,
)

data class EqualizerConfig(
    val enabled: Boolean,
    val bandsDb: List<Float>, // ten values, 31 Hz through 16 kHz
    val preampDb: Float,
) {
    companion object {
        val FLAT = EqualizerConfig(false, List(10) { 0f }, 0f)
    }
}

data class DelayConfig(
    val timeMs: Int,
    val feedback: Float,
    val mix: Float,
)

data class ReverbConfig(
    val preset: ReverbPreset,
    val mix: Float,
    val algorithm: ReverbAlgorithm,
)

data class SpatialConfig(
    val enabled: Boolean,
    val direction: OrbitDirection,
    val periodSeconds: Float,
)
```

Keep validation in the model boundary, not only in slider widgets. Values restored from older app versions or malformed preferences must never reach a DSP processor unchecked. Clamp infinities and NaN explicitly.

On Android, keep the current config reference volatile/atomic. A processor should sample the reference once at a buffer boundary and update its local coefficients/state only when the relevant part changes. Avoid locks, allocations and method-channel calls in the per-sample loop.

### 5.2 Processor factory and ownership

Create a per-player bundle:

```kotlin
@UnstableApi
class LoopinAudioProcessorBundle(
    configProvider: () -> LoopinDspConfig,
) {
    val equalizer = LoopinEqualizerAudioProcessor(configProvider)
    val delay = LoopinEchoAudioProcessor(configProvider)
    val reverb = LoopinReverbProcessor(configProvider)
    val crossfade = LoopinCrossfadeAudioProcessor()
    val sleepFade = LoopinSleepFadeAudioProcessor()
    val spatial = LoopinSpatialAudioProcessor(configProvider, sharedOrbit)

    fun orderedProcessors(): Array<AudioProcessor> = arrayOf(
        equalizer,
        delay,
        reverb,
        crossfade,
        sleepFade,
        spatial,
    )
}
```

This is an architectural sketch, not drop-in code: adapt the order to Loopin's actual `DefaultAudioSink` setup, and place speed processing correctly. `sharedOrbit` should be playback-wide, but audio filter state must remain per-player.

`LoopinNativeAudioEngine.buildPlayer()` should create a new bundle and pass it into a new renderer factory for that player. Keep a reference to the bundle beside that player if explicit reset/release is required.

### 5.3 Flutter/native bridge

Prefer a single atomic bridge update rather than separate calls for each slider. For example:

```json
{
  "equalizer": {
    "enabled": true,
    "bandsDb": [0, 1, 2, 1, 0, 0, 1, 2, 1, 0],
    "preampDb": -2
  },
  "delay": {
    "enabled": false,
    "timeMs": 400,
    "feedback": 0.45,
    "mix": 0.30
  },
  "reverb": {
    "enabled": true,
    "preset": "HALL",
    "mix": 0.20,
    "algorithm": "SCHROEDER"
  },
  "spatial": {
    "enabled": false,
    "direction": "LEFT_TO_RIGHT",
    "periodSeconds": 10.0
  }
}
```

The exact Flutter `MethodChannel` shape can differ, but update it atomically. Return an explicit success/error result and log bridge failures in debug diagnostics. Do not silently swallow malformed configuration; playback should continue, but the app should know that the effect could not be applied.

### 5.4 Preferences and backwards compatibility

Extend `AudioSettings` and `AudioSettingsService` with typed settings. Preserve the existing five-band map during migration.

Suggested migration:

1. Read the existing five bands at 60, 230, 910, 3600 and 14000 Hz.
2. Convert them to a frequency/gain curve in log-frequency space.
3. Evaluate that curve at the ten SimpMusic frequencies.
4. Clamp each result to the chosen EQ range.
5. Compute a conservative negative preamp from the maximum positive gain.
6. Persist the migrated ten-band format and a schema version.
7. Keep a fallback reader for older preferences for at least one compatibility cycle.

Persist effect parameters and enabled switches separately. A preset name should be derived from the active values where possible; this avoids stale labels when the user manually edits a preset.

---

## 6. Implementation phases for Loopin

### Phase 0 — Playback-path audit (must happen first)

- Trace whether normal playback is using `just_audio` or `LoopinNativeAudioEngine` for each scenario.
- Identify all ExoPlayer creation points: primary, incoming crossfade, preloaded player, restored playback and background service.
- Decide the single Android DSP integration strategy from Section 4.
- Verify output format, channel count, sample rate and PCM encoding at the processor boundary.
- Verify current media offload behaviour. Custom DSP generally requires decoded PCM through the processor chain; disable offload while any incompatible custom DSP is active and restore it when all effects are bypassed.

**Acceptance:** EQ/reverb settings cannot be enabled in the UI while the active playback route silently bypasses their processor chain.

### Phase 1 — DSP state + safe processor lifecycle

- Add `LoopinDspConfig` and strict range validation.
- Make processor instances per player; share only immutable settings and the playback-wide 8D orbit clock.
- Add processor-chain construction to `LoopinRenderersFactory`.
- Implement a true bypass path when an effect is disabled/flat.
- Reset or flush delay/reverb history on seek, format changes and release. Avoid a previous track's tail bleeding into a new track unless explicitly designed as a transition effect.
- Ensure config changes are applied at buffer boundaries and do not rebuild arrays on every pointer-move event.

**Acceptance:** toggles while playing do not glitch; primary and incoming crossfade processors do not share mutable signal state.

### Phase 2 — Equalizer

- Implement ten peaking biquad bands using the EQ Cookbook equations.
- Use one coefficient definition and Q value across all supported Android playback modes.
- Store ten gains plus preamp; clamp band gains and preamp.
- Apply preamp before EQ bands.
- Rebuild coefficients only when the curve or sample rate changes.
- Bypass for flat/off; identity stages for bands above Nyquist.
- Use a local draft while dragging the curve; commit only on gesture end.
- Add presets and infer active preset by comparing actual gains.
- Add a 5-band-to-10-band migration.

**Acceptance:** impulse/sine sweep tests match expected band response; no clipping under full-scale test signals at maximum supported EQ boost; switching presets does not pop.

### Phase 3 — Delay / echo

- Add a bounded multi-tap delay with a circular/ring buffer per channel.
- Start with the SimpMusic control contract (20–2000 ms, feedback up to 0.9, mix 0–1, maximum 12 taps), then tune the UI defaults by listening tests.
- Bound allocated memory using sample rate, channel count, max delay and max tap count.
- Compute the tap envelope and output headroom before processing.
- Keep delay state per player and flush it on seek/track discontinuity.
- Commit slider values on release; update the processor through the immutable settings snapshot.

**Acceptance:** no runaway feedback, no out-of-range buffer access at 44.1/48/96 kHz, and no previous-track echo after a seek or abrupt transition.

### Phase 4 — Reverb

- Keep the current Schroeder processor as the low-CPU implementation.
- Add Room/Hall/Plate/Cathedral parameter presets with explicit RT60, predelay and damping semantics.
- For a higher-quality mode, implement deterministic stereo impulse generation and partitioned convolution similar to SimpMusic.
- Ensure wet/dry frames remain exactly aligned despite partition latency.
- Normalize impulse energy to keep preset loudness comparable.
- Cache generated impulse responses by preset, sample rate and DSP algorithm version. Keep cache bounded and clear obsolete versions.
- Measure CPU, memory and latency on low-end hardware before exposing the convolution option by default.

**Acceptance:** preset changes are click-free, the dry signal never drifts against the wet output, and preset loudness does not jump simply because the impulse duration changes.

### Phase 5 — 8D spatial audio

- Keep basic left/right pan separate from binaural spatialization.
- Implement orbit phase as a monotonic time-derived value, not a periodic Dart timer that emits UI updates as audio control.
- Freeze phase on pause and resume continuously.
- Implement separate left/right head-shadow filters and interaural delay; retain stereo content and avoid muting the far ear.
- Smooth enable/disable and direction changes with a short ramp (SimpMusic uses 50 ms).
- Apply after speed processing if period should remain in wall-clock seconds.
- Test mono inputs, stereo inputs, low sample-rate streams and output-device changes.

**Acceptance:** no sudden position reset at track transition; no hard mute at the orbit edges; no clipping when the source is already near full scale.

### Phase 6 — Flutter UI and persistence

- Extend the existing dark Audio Settings page rather than introducing another unrelated settings destination.
- Keep EQ curve and preset editing in the existing design language.
- Add separate Delay, Reverb and Spatial audio sections with independent switches.
- Show parameter units (dB, ms, %, seconds) and make defaults conservative.
- While sliders are dragged, show draft values locally; submit one change when released.
- Disable or explain controls unavailable on a playback route (for example casting or non-Android/web paths).
- Persist all settings across app restarts and engine changes.

**Acceptance:** stored values, UI values and active native DSP state always agree; unsupported playback paths report a clear disabled state.

### Phase 7 — Automated DSP and playback regression tests

Add unit tests for:

- EQ coefficient identity at 0 dB, coefficient finiteness and stability across all sample rates.
- Expected gain near each band centre and bounded response outside it.
- Preamp/headroom behaviour with multiple positive bands.
- Delay tap count, geometric decay, max allocation and NaN/infinity input handling.
- Reverb impulse deterministic output, finite values, unit energy and left/right decorrelation.
- Convolver input/output frame accounting and dry/wet sample alignment.
- 8D phase wrap, direction reversal, pause/resume and no phase reset on track transition.
- Processor isolation: two concurrent players must not share ring-buffer, filter-history or convolver state.

Add Android integration tests / manual device matrix for:

- Bluetooth headset connect/disconnect and route changes.
- Background playback and screen lock.
- Incoming/outgoing crossfade.
- Seek, next, previous, repeat and queue replacement.
- Audio focus loss/ducking and phone calls.
- Media offload on/off transitions.
- PCM16 vs PCM float, mono/stereo and 44.1/48/96 kHz.
- A low-memory/low-CPU Android device.

---

## 7. Performance and audio correctness rules

1. **Never allocate per sample.** Allocate delay lines, convolution buffers and coefficient arrays only when a stream format or relevant configuration changes.
2. **No locks in the sample loop.** Use a safely published immutable config reference; snapshot it once per input buffer.
3. **Per-player state is mandatory.** Never share delay lines, filter history or convolver instances across simultaneous ExoPlayers.
4. **Avoid rebuilding the filter graph on every slider pixel.** Use local UI drafts and apply on release or a debounced boundary.
5. **Plan for headroom.** EQ, echo and reverb can sum above unity. Add preamp/limiting or controlled saturation; do not simply hard-clip every processed sample and call it safe.
6. **Flush tails on timeline discontinuities.** On seek or track replacement, clear the old track's effect history unless the transition intentionally carries it.
7. **Disable audio offload when required.** A hardware offload path may bypass custom PCM processors. Only enable offload when the current DSP configuration is fully bypassed and the device/Media3 path supports it.
8. **Keep processor order explicit.** Echo/reverb should normally be track-scoped before crossfade. 8D can sit after time stretching when its orbit is wall-clock timed.
9. **Avoid Android AudioEffect as the primary portable DSP.** `android.media.audiofx.Equalizer` and environmental effects depend on device audio HAL capabilities and tuning. They may be used as optional device-specific fallbacks, not as the canonical Loopin sound.
10. **Preserve playback when DSP fails.** An invalid effect configuration should bypass that effect and log/report the failure; it must never crash or stop music playback.

---

## 8. Licensing and reimplementation boundary

SimpMusic is licensed under GPL-3.0. Before copying source files, porting substantial code, or adapting its implementation directly, review the repository and submodule license texts and Loopin's distribution/licensing requirements. This guide describes the inspected design and points to the source files; it does not include copied implementation bodies. The DSP formulas and high-level signal-processing concepts can be independently implemented, but direct code reuse or derivative distribution may trigger GPL obligations. Keep attribution and license compliance explicit if any code is reused.

---

## 9. Recommended first PR scope

Do not attempt EQ, convolution reverb, echo and binaural 8D in one large change. The safest first PR should be:

1. Add a typed `LoopinDspConfig` and Dart/native bridge.
2. Fix per-player processor ownership in the native engine.
3. Install an ordered processor chain without changing existing sound when every effect is disabled.
4. Port the 10-band EQ with headroom protection and preserve/migrate the current five-band settings.
5. Add tests for processor bypass, coefficient response, clipping protection and crossfade isolation.

Then add delay, preset reverb, convolution reverb and binaural 8D in separate PRs. This keeps regressions attributable and lets Loopin validate battery/CPU impact at each step.

---

## 10. Source links

### SimpMusic

- [SimpMusic repository](https://github.com/maxrave-dev/SimpMusic)
- [Equalizer UI](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/EqualizerSection.kt)
- [Equalizer presets](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/EqualizerPresets.kt)
- [Audio effects UI](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/ui/screen/home/AudioEffectsSection.kt)
- [Settings ViewModel](https://github.com/maxrave-dev/SimpMusic/blob/dev/composeApp/src/commonMain/kotlin/com/maxrave/simpmusic/viewModel/SettingsViewModel.kt)

### SimpMusic core submodule

- [Shared effect settings and delay math](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/AudioEffects.kt)
- [Generated reverb impulse response](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/ReverbImpulseResponse.kt)
- [8D binaural model](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/EightDEffect.kt)
- [8D orbit state](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/data/player/EightDOrbit.kt)
- [Player DSP interface](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonMain/kotlin/com/maxrave/domain/mediaservice/player/MediaPlayerInterface.kt)
- [Android equalizer processor](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/EqualizerAudioProcessor.kt)
- [Android echo processor](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/EchoAudioProcessor.kt)
- [Android convolution reverb processor](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/ConvolutionReverbAudioProcessor.kt)
- [Android 8D processor](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/audio/EightDAudioProcessor.kt)
- [Media3 processor-chain integration](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media3/src/main/java/com/maxrave/media3/exoplayer/CrossfadeExoPlayerAdapter.kt)
- [Desktop FFmpeg filter graphs](https://github.com/maxrave-dev/core/blob/1332ef90bfae2bb2f5ab228371aabfef7daef14f/media/media-jvm/src/main/java/com/simpmusic/media_jvm/mpv/MpvEffectGraphs.kt)
- [DSP/domain tests](https://github.com/maxrave-dev/core/tree/1332ef90bfae2bb2f5ab228371aabfef7daef14f/domain/src/commonTest/kotlin/com/maxrave/domain/data/player)

### Loopin current integration points

- [Native Media3 engine](https://github.com/Vishnu0074/loopin/blob/master/android/app/src/main/kotlin/vishnu/origin/loopin/audio/LoopinNativeAudioEngine.kt)
- [Native renderer factory](https://github.com/Vishnu0074/loopin/blob/master/android/app/src/main/kotlin/vishnu/origin/loopin/audio/LoopinRenderersFactory.kt)
- [Current Schroeder reverb processor](https://github.com/Vishnu0074/loopin/blob/master/android/app/src/main/kotlin/vishnu/origin/loopin/audio/LoopinReverbAudioProcessor.kt)
- [Flutter effects bridge](https://github.com/Vishnu0074/loopin/blob/master/lib/services/audio_effects_service.dart)
- [Native engine bridge](https://github.com/Vishnu0074/loopin/blob/master/lib/services/native_audio_engine_service.dart)
- [Flutter audio settings model](https://github.com/Vishnu0074/loopin/blob/master/lib/models/audio_settings.dart)
- [Global audio service](https://github.com/Vishnu0074/loopin/blob/master/lib/services/audio_service.dart)
- [Audio settings screen](https://github.com/Vishnu0074/loopin/blob/master/lib/screens/audio_settings_page.dart)

---

**Bottom line:** port SimpMusic's DSP concepts and backend boundaries, not its Compose/Kotlin UI. For Loopin, the first critical engineering task is to make the Android Media3 processor chain the consistent place where effects run, with independent per-player processor state. Then implement the ten-band EQ and delay safely, and treat convolution reverb and true binaural 8D as separate higher-complexity milestones.
