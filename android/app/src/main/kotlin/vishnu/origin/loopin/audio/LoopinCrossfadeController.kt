package vishnu.origin.loopin.audio

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer

/**
 * Coordinates a native equal-power fade between two already-prepared ExoPlayers.
 *
 * The caller must prepare the incoming player and wait for STATE_READY before
 * calling start(). Queue ownership and MediaSession ownership remain with the
 * caller; this class only coordinates the two native output gains.
 */
@UnstableApi
class LoopinCrossfadeController(
    private val handler: Handler = Handler(Looper.getMainLooper()),
    private val frameIntervalMs: Long = 16L,
) {
    private var generation = 0
    private var activeRunnable: Runnable? = null

    fun start(
        outgoing: ExoPlayer,
        incoming: ExoPlayer,
        durationMs: Long,
        onCompleted: () -> Unit,
    ) {
        require(outgoing !== incoming) { "Crossfade requires two distinct ExoPlayer instances." }
        check(incoming.playbackState == Player.STATE_READY) {
            "Incoming player must be prepared and ready before crossfade starts."
        }

        cancelScheduledFade()
        val token = ++generation
        val duration = durationMs.coerceAtLeast(1L)
        val startedAt = SystemClock.elapsedRealtime()

        outgoing.volume = 1f
        incoming.volume = 0f
        incoming.play()

        val task = object : Runnable {
            override fun run() {
                if (token != generation) return
                val elapsed = (SystemClock.elapsedRealtime() - startedAt).coerceAtLeast(0L)
                val progress = (elapsed.toFloat() / duration.toFloat()).coerceIn(0f, 1f)
                val gains = LoopinCrossfadeCurve.gains(progress)
                outgoing.volume = gains.outgoing
                incoming.volume = gains.incoming

                if (progress >= 1f) {
                    activeRunnable = null
                    outgoing.pause()
                    outgoing.volume = 1f
                    incoming.volume = 1f
                    onCompleted()
                } else {
                    handler.postDelayed(this, frameIntervalMs.coerceAtLeast(8L))
                }
            }
        }
        activeRunnable = task
        handler.post(task)
    }

    /**
     * Stops the fade and restores a single full-volume output.
     * When keepIncoming is false, the incoming player is paused.
     */
    fun cancel(
        outgoing: ExoPlayer,
        incoming: ExoPlayer,
        keepIncoming: Boolean = false,
    ) {
        cancelScheduledFade()
        generation++
        outgoing.volume = 1f
        incoming.volume = 1f
        if (!keepIncoming) incoming.pause()
    }

    private fun cancelScheduledFade() {
        activeRunnable?.let(handler::removeCallbacks)
        activeRunnable = null
    }
}
