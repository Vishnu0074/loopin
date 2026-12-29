package com.example.loopin.audio

import android.content.Context
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionParameters.AudioOffloadPreferences
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer

/**
 * Coordinates Media3 ExoPlayer playback with LoopinRenderersFactory,
 * LoopinReverbAudioProcessor, and LoopinCrossfadeController.
 */
@UnstableApi
class LoopinNativeAudioEngine(private val context: Context) {
    @Volatile
    private var dspConfig = LoopinDspConfig()
    private val crossfadeController = LoopinCrossfadeController()

    private var primaryPlayer: ExoPlayer? = null
    private var incomingPlayer: ExoPlayer? = null
    private var primaryOffloadDisabled: Boolean? = null
    private var incomingOffloadDisabled: Boolean? = null
    private var pendingCrossfadeListener: Player.Listener? = null

    private fun buildPlayer(): ExoPlayer {
        val renderersFactory = LoopinRenderersFactory(context) { dspConfig }
        return ExoPlayer.Builder(context, renderersFactory)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                    .build(),
                true,
            )
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .setHandleAudioBecomingNoisy(true)
            .build()
    }

    private fun ensurePrimary(): ExoPlayer {
        return primaryPlayer ?: buildPlayer().also {
            primaryPlayer = it
            primaryOffloadDisabled = null
            applyOffloadPreference(it, isPrimary = true)
        }
    }

    private fun applyOffloadPreference(player: ExoPlayer, isPrimary: Boolean) {
        val dspActive = dspConfig.isAnyDspActive
        val prev = if (isPrimary) primaryOffloadDisabled else incomingOffloadDisabled
        if (prev == dspActive) return
        if (isPrimary) {
            primaryOffloadDisabled = dspActive
        } else {
            incomingOffloadDisabled = dspActive
        }
        val mode = if (dspActive) {
            AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_DISABLED
        } else {
            AudioOffloadPreferences.AUDIO_OFFLOAD_MODE_ENABLED
        }
        player.trackSelectionParameters = player.trackSelectionParameters
            .buildUpon()
            .setAudioOffloadPreferences(
                AudioOffloadPreferences.Builder()
                    .setAudioOffloadMode(mode)
                    .build(),
            )
            .build()
    }

    fun setDspConfig(config: LoopinDspConfig) {
        dspConfig = config
        primaryPlayer?.let { applyOffloadPreference(it, isPrimary = true) }
        incomingPlayer?.let { applyOffloadPreference(it, isPrimary = false) }
    }

    fun ownsSession(sessionId: Int): Boolean =
        sessionId > 0 &&
            (primaryPlayer?.audioSessionId == sessionId ||
                incomingPlayer?.audioSessionId == sessionId)

    fun setReverb(wetMix: Float, roomSize: Float, damping: Float, ambience: Float = 0f) {
        setDspConfig(
            dspConfig.copy(
                reverbMix = wetMix.coerceIn(0f, 1f),
                ambience = ambience.coerceIn(0f, 1f),
            ),
        )
    }

    fun setBalance(balance: Float) {
        val clamped = balance.coerceIn(-1f, 1f)
        setDspConfig(
            dspConfig.copy(
                balance = clamped,
                spatialActive = kotlin.math.abs(clamped) > 0.001f || dspConfig.spatialActive,
            ),
        )
    }

    fun setEq(
        equalizerEnabled: Boolean,
        eqIntensity: Float,
        bandsDb: Map<Float, Float> = emptyMap(),
    ) {
        setDspConfig(
            dspConfig.copy(
                equalizerEnabled = equalizerEnabled,
                eqIntensity = eqIntensity.coerceIn(0f, 1f),
                bandsDb = bandsDb,
            ),
        )
    }

    fun setSpatialActive(active: Boolean) {
        setDspConfig(dspConfig.copy(spatialActive = active))
    }

    fun setQueue(
        urls: List<String>,
        startIndex: Int,
        startPositionMs: Long,
        autoPlay: Boolean,
    ) {
        cancelCrossfade(keepIncoming = false)
        val indexed = urls.mapIndexedNotNull { idx, url ->
            val clean = url.trim()
            if (clean.isEmpty()) null else idx to MediaItem.fromUri(clean)
        }
        if (indexed.isEmpty()) return
        val mappedPosition = indexed.indexOfFirst { it.first == startIndex }
            .let { if (it >= 0) it else 0 }
        val player = ensurePrimary()
        player.setMediaItems(
            indexed.map { it.second },
            mappedPosition,
            startPositionMs.coerceAtLeast(0L),
        )
        player.prepare()
        player.playWhenReady = autoPlay
    }

    fun play() {
        ensurePrimary().play()
    }

    fun pause() {
        cancelCrossfade(keepIncoming = false)
        primaryPlayer?.pause()
    }

    fun seek(positionMs: Long, index: Int?) {
        cancelCrossfade(keepIncoming = false)
        val player = ensurePrimary()
        if (index != null && index in 0 until player.mediaItemCount) {
            player.seekTo(index, positionMs.coerceAtLeast(0L))
        } else {
            player.seekTo(positionMs.coerceAtLeast(0L))
        }
    }

    fun setSpeed(speed: Float) {
        ensurePrimary().setPlaybackSpeed(speed.coerceIn(0.25f, 2.5f))
    }

    fun setVolume(volume: Float) {
        ensurePrimary().volume = volume.coerceIn(0f, 1f)
    }

    fun crossfadeTo(url: String, durationMs: Long, startPositionMs: Long = 0L) {
        if (url.isBlank()) return
        val outgoing = ensurePrimary()
        cancelCrossfade(keepIncoming = false)

        val incoming = buildPlayer()
        incomingPlayer = incoming
        incomingOffloadDisabled = null
        applyOffloadPreference(incoming, isPrimary = false)
        incoming.setMediaItem(MediaItem.fromUri(url), startPositionMs.coerceAtLeast(0L))
        incoming.volume = 0f

        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_READY && incomingPlayer === incoming) {
                    incoming.removeListener(this)
                    pendingCrossfadeListener = null
                    crossfadeController.start(outgoing, incoming, durationMs) {
                        val oldPrimary = primaryPlayer
                        primaryPlayer = incoming
                        incomingPlayer = null
                        if (oldPrimary != null && oldPrimary !== incoming) {
                            oldPrimary.release()
                        }
                    }
                }
            }
        }
        pendingCrossfadeListener = listener
        incoming.addListener(listener)
        incoming.prepare()
    }

    fun cancelCrossfade(keepIncoming: Boolean = false) {
        val incoming = incomingPlayer ?: return
        pendingCrossfadeListener?.let(incoming::removeListener)
        pendingCrossfadeListener = null
        val outgoing = primaryPlayer
        if (outgoing != null) {
            crossfadeController.cancel(outgoing, incoming, keepIncoming = keepIncoming)
        }
        if (!keepIncoming) {
            incoming.release()
            incomingPlayer = null
        }
    }

    fun getState(): Map<String, Any?> {
        val player = primaryPlayer
        return mapOf(
            "playing" to (player?.isPlaying == true),
            "positionMs" to (player?.currentPosition ?: 0L),
            "durationMs" to (player?.duration?.takeIf { it > 0L } ?: 0L),
            "currentIndex" to (player?.currentMediaItemIndex ?: 0),
            "playbackState" to (player?.playbackState ?: Player.STATE_IDLE),
            "audioSessionId" to (player?.audioSessionId ?: 0),
            "reverbWetMix" to dspConfig.reverbMix.toDouble(),
            "reverbRoomSize" to (0.45 + dspConfig.ambience * 0.45).coerceIn(0.0, 0.95),
            "reverbDamping" to (0.42 - dspConfig.ambience * 0.25).coerceIn(0.02, 0.95),
        )
    }

    fun release() {
        cancelCrossfade(keepIncoming = false)
        primaryPlayer?.release()
        primaryPlayer = null
        dspConfig = LoopinDspConfig()
    }
}
