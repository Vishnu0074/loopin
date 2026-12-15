package vishnu.origin.loopin.audio

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin

/**
 * Per-player Media3 PCM peaking biquad equalizer with automatic headroom preamp.
 * Reads an immutable [LoopinDspConfig] snapshot and keeps filter state local
 * to this processor instance.
 */
@UnstableApi
class LoopinEqualizerAudioProcessor(
    private val configProvider: () -> LoopinDspConfig,
) : BaseAudioProcessor() {

    private class BiquadFilter(
        val b0: Float,
        val b1: Float,
        val b2: Float,
        val a1: Float,
        val a2: Float,
    ) {
        private val x1 = FloatArray(2)
        private val x2 = FloatArray(2)
        private val y1 = FloatArray(2)
        private val y2 = FloatArray(2)

        fun process(channel: Int, input: Float): Float {
            val out = b0 * input + b1 * x1[channel] + b2 * x2[channel] -
                a1 * y1[channel] - a2 * y2[channel]
            x2[channel] = x1[channel]
            x1[channel] = input
            y2[channel] = y1[channel]
            y1[channel] = out
            return out
        }

        fun reset() {
            x1.fill(0f)
            x2.fill(0f)
            y1.fill(0f)
            y2.fill(0f)
        }
    }

    private var sampleRate = 0
    private var channelCount = 0
    private var encoding = C.ENCODING_INVALID
    private var cachedConfig: LoopinDspConfig? = null
    private var cachedSampleRate = 0
    private var filters: List<BiquadFilter> = emptyList()
    private var preampLinear = 1f

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val supported = inputAudioFormat.encoding == C.ENCODING_PCM_16BIT ||
            inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT
        if (!supported || inputAudioFormat.channelCount !in 1..2) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        sampleRate = inputAudioFormat.sampleRate
        channelCount = inputAudioFormat.channelCount
        encoding = inputAudioFormat.encoding
        rebuildFiltersIfNeeded(force = true)
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        rebuildFiltersIfNeeded(force = false)

        val bytesPerSample = if (encoding == C.ENCODING_PCM_FLOAT) 4 else 2
        val frameSize = bytesPerSample * channelCount
        val frameCount = inputBuffer.remaining() / frameSize
        val output = replaceOutputBuffer(frameCount * frameSize).order(ByteOrder.LITTLE_ENDIAN)
        val input = inputBuffer.order(ByteOrder.LITTLE_ENDIAN)

        if (filters.isEmpty()) {
            output.put(input)
            output.flip()
            return
        }

        val gain = preampLinear
        val activeFilters = filters
        repeat(frameCount) {
            for (ch in 0 until channelCount) {
                var sample = if (encoding == C.ENCODING_PCM_FLOAT) {
                    input.float
                } else {
                    input.short.toFloat() / 32768f
                }
                sample *= gain
                for (i in activeFilters.indices) {
                    sample = activeFilters[i].process(ch, sample)
                }
                if (encoding == C.ENCODING_PCM_FLOAT) {
                    output.putFloat(sample.coerceIn(-1f, 1f))
                } else {
                    val pcm = (sample.coerceIn(-1f, 0.9999695f) * 32768f).toInt()
                    output.putShort(pcm.coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort())
                }
            }
        }
        output.flip()
        inputBuffer.position(inputBuffer.limit())
    }

    private fun rebuildFiltersIfNeeded(force: Boolean) {
        val cfg = configProvider()
        if (!force && cfg == cachedConfig && sampleRate == cachedSampleRate) return
        cachedConfig = cfg
        cachedSampleRate = sampleRate

        if (sampleRate <= 0 || !cfg.isEqActive) {
            filters = emptyList()
            preampLinear = 1f
            return
        }

        val freqs = if (cfg.bandsDb.isNotEmpty()) {
            cfg.bandsDb.keys.sorted()
        } else {
            listOf(60f, 230f, 910f, 3600f, 14000f)
        }

        val eqIntensity = cfg.eqIntensity.coerceIn(0f, 1f)
        val computed = ArrayList<Pair<Float, Float>>(freqs.size)
        var maxPositiveDb = 0f

        for (freq in freqs) {
            if (freq <= 10f || freq >= sampleRate * 0.45f) continue
            val storedGain = if (cfg.equalizerEnabled) (cfg.bandsDb[freq] ?: 0f) else 0f
            val warmGain = when {
                freq < 120f -> 6.0f * eqIntensity
                freq < 500f -> 4.0f * eqIntensity
                freq < 1500f -> 1.2f * eqIntensity
                freq < 6000f -> -2.0f * eqIntensity
                else -> -4.5f * eqIntensity
            }
            val totalDb = (storedGain + warmGain).coerceIn(-15f, 15f)
            if (abs(totalDb) > 0.05f) {
                computed.add(freq to totalDb)
                if (totalDb > maxPositiveDb) maxPositiveDb = totalDb
            }
        }

        if (computed.isEmpty()) {
            filters = emptyList()
            preampLinear = 1f
            return
        }

        // Apply automatic headroom cut (+2 dB margin for overlapping Q=1.41 skirts)
        // to prevent digital clipping when bands boost.
        val preampDb = if (maxPositiveDb > 0f) -(maxPositiveDb + 2.0f) else 0f
        preampLinear = 10.0.pow(preampDb / 20.0).toFloat()

        val q = 1.41
        filters = computed.map { (freq, gainDb) ->
            val a = 10.0.pow(gainDb / 40.0)
            val w0 = 2.0 * PI * freq / sampleRate.toDouble()
            val alpha = sin(w0) / (2.0 * q)
            val cosW0 = cos(w0)
            val a0 = 1.0 + alpha / a
            BiquadFilter(
                b0 = ((1.0 + alpha * a) / a0).toFloat(),
                b1 = ((-2.0 * cosW0) / a0).toFloat(),
                b2 = ((1.0 - alpha * a) / a0).toFloat(),
                a1 = ((-2.0 * cosW0) / a0).toFloat(),
                a2 = ((1.0 - alpha / a) / a0).toFloat(),
            )
        }
    }

    override fun onFlush() {
        super.onFlush()
        filters.forEach { it.reset() }
    }

    override fun onReset() {
        super.onReset()
        sampleRate = 0
        channelCount = 0
        encoding = C.ENCODING_INVALID
        cachedConfig = null
        cachedSampleRate = 0
        filters = emptyList()
        preampLinear = 1f
    }
}
