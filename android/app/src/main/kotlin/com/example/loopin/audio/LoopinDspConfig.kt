package com.example.loopin.audio

/**
 * Immutable DSP configuration snapshot shared safely across per-player Media3
 * AudioProcessor instances.
 */
data class LoopinDspConfig(
    val equalizerEnabled: Boolean = false,
    val eqIntensity: Float = 0f,
    val bandsDb: Map<Float, Float> = emptyMap(),
    val reverbMix: Float = 0f,
    val ambience: Float = 0f,
    val balance: Float = 0f,
    val spatialActive: Boolean = false,
) {
    val isEqActive: Boolean
        get() = (equalizerEnabled && bandsDb.values.any { kotlin.math.abs(it) > 0.05f }) ||
            eqIntensity > 0.001f

    val isReverbActive: Boolean
        get() = reverbMix > 0.001f || ambience > 0.001f

    val isAnyDspActive: Boolean
        get() = isEqActive || isReverbActive || spatialActive || kotlin.math.abs(balance) > 0.001f
}
