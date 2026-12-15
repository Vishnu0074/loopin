package vishnu.origin.loopin.audio

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** Equal-power gains for a two-player crossfade. */
object LoopinCrossfadeCurve {
    data class Gains(val outgoing: Float, val incoming: Float)

    fun gains(progress: Float): Gains {
        val angle = progress.coerceIn(0f, 1f) * (PI.toFloat() / 2f)
        return Gains(
            outgoing = cos(angle).coerceIn(0f, 1f),
            incoming = sin(angle).coerceIn(0f, 1f),
        )
    }
}
