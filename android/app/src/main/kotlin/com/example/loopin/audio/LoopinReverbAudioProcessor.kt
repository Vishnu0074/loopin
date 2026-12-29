package com.example.loopin.audio

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Random
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Per-player Media3 PCM partitioned convolution reverb + stereo ambience processor.
 * Synthesizes a deterministic stereo impulse response (with pre-delay, early
 * reflections, progressive high-frequency damping, and unit-energy normalization)
 * and runs overlap-add FFT convolution with sample-aligned dry/wet blending.
 */
@UnstableApi
class LoopinReverbAudioProcessor(
    private val configProvider: () -> LoopinDspConfig,
) : BaseAudioProcessor() {

    companion object {
        private const val BLOCK_SIZE = 1024
        private const val FFT_SIZE = BLOCK_SIZE * 2
        private const val MAX_PARTITIONS = 32
    }

    private var sampleRate = 0
    private var channelCount = 0
    private var encoding = C.ENCODING_INVALID

    private var cachedSampleRate = 0
    private var cachedAmbienceStep = -1
    private var numPartitions = 0

    @Volatile
    private var irSpectra: Array<Array<FloatArray>> = emptyArray()
    private val irCache = HashMap<Long, Array<Array<FloatArray>>>()
    @Volatile
    private var buildingKey: Long = -1L

    // Frequency-domain delay line: [channel][partition][2 * FFT_SIZE]
    private var fdl: Array<Array<FloatArray>> = emptyArray()
    private var fdlHead = 0

    // Overlap-add tail & input block accumulator per channel
    private var overlapTail: Array<FloatArray> = emptyArray()
    private var dryBlock: Array<FloatArray> = emptyArray()
    private var blockFill = 0

    // Scratch buffers for FFT/IFFT
    private val fftWork = FloatArray(FFT_SIZE * 2)
    private val accumSpectrum = FloatArray(FFT_SIZE * 2)

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val supported = inputAudioFormat.encoding == C.ENCODING_PCM_16BIT ||
            inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT
        if (!supported || inputAudioFormat.channelCount !in 1..2) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        sampleRate = inputAudioFormat.sampleRate
        channelCount = inputAudioFormat.channelCount
        encoding = inputAudioFormat.encoding
        allocateBuffers()
        rebuildImpulseIfNeeded(configProvider(), force = true)
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val cfg = configProvider()
        rebuildImpulseIfNeeded(cfg, force = false)

        val bytesPerSample = if (encoding == C.ENCODING_PCM_FLOAT) 4 else 2
        val frameSize = bytesPerSample * channelCount
        val frameCount = inputBuffer.remaining() / frameSize
        val input = inputBuffer.order(ByteOrder.LITTLE_ENDIAN)

        if (!cfg.isReverbActive && blockFill == 0) {
            val output = replaceOutputBuffer(frameCount * frameSize).order(ByteOrder.LITTLE_ENDIAN)
            val bal = cfg.balance.coerceIn(-1f, 1f)
            if (channelCount == 2 && kotlin.math.abs(bal) > 0.001f) {
                val leftGain = (1f - max(0f, bal)).coerceIn(0f, 1f)
                val rightGain = (1f + min(0f, bal)).coerceIn(0f, 1f)
                for (i in 0 until frameCount) {
                    writeSample(output, readSample(input) * leftGain)
                    writeSample(output, readSample(input) * rightGain)
                }
            } else {
                output.put(input)
            }
            output.flip()
            return
        }

        val maxOutFrames = ((blockFill + frameCount) / BLOCK_SIZE) * BLOCK_SIZE
        val output = replaceOutputBuffer(maxOutFrames * frameSize).order(ByteOrder.LITTLE_ENDIAN)

        val mix = max(cfg.reverbMix, cfg.ambience * 0.35f).coerceIn(0f, 1f)
        val ambience = cfg.ambience.coerceIn(0f, 1f)
        val width = 1f + ambience * 0.65f

        var remaining = frameCount
        while (remaining > 0) {
            val take = min(remaining, BLOCK_SIZE - blockFill)
            for (i in 0 until take) {
                if (channelCount == 2) {
                    val dryL = readSample(input)
                    val dryR = readSample(input)
                    val mid = 0.5f * (dryL + dryR)
                    val side = 0.5f * (dryL - dryR) * width
                    dryBlock[0][blockFill + i] = (mid + side).coerceIn(-1f, 1f)
                    dryBlock[1][blockFill + i] = (mid - side).coerceIn(-1f, 1f)
                } else {
                    dryBlock[0][blockFill + i] = readSample(input)
                }
            }
            blockFill += take
            remaining -= take

            if (blockFill == BLOCK_SIZE) {
                processBlock(output, BLOCK_SIZE, mix)
                blockFill = 0
            }
        }

        output.flip()
        inputBuffer.position(inputBuffer.limit())
    }

    override fun onQueueEndOfStream() {
        if (blockFill > 0 && sampleRate > 0 && channelCount in 1..2) {
            val cfg = configProvider()
            val bytesPerSample = if (encoding == C.ENCODING_PCM_FLOAT) 4 else 2
            val frameSize = bytesPerSample * channelCount
            val output = replaceOutputBuffer(blockFill * frameSize).order(ByteOrder.LITTLE_ENDIAN)
            for (ch in 0 until channelCount) {
                dryBlock[ch].fill(0f, blockFill, BLOCK_SIZE)
            }
            val mix = max(cfg.reverbMix, cfg.ambience * 0.35f).coerceIn(0f, 1f)
            processBlock(output, blockFill, mix)
            blockFill = 0
            output.flip()
        }
    }

    private fun processBlock(output: ByteBuffer, emitCount: Int, mix: Float) {
        val localIr = irSpectra
        val localPartitions = if (localIr.isNotEmpty()) localIr[0].size else 0
        if (localPartitions == 0 || fdl.isEmpty()) {
            for (i in 0 until emitCount) {
                for (ch in 0 until channelCount) {
                    writeSample(output, dryBlock[ch][i])
                }
            }
            return
        }

        val wetOut = Array(channelCount) { FloatArray(BLOCK_SIZE) }
        val dryGain = 1f - mix * 0.85f
        val wetGain = mix * 0.85f

        for (ch in 0 until channelCount) {
            fftWork.fill(0f)
            for (i in 0 until BLOCK_SIZE) {
                fftWork[i * 2] = dryBlock[ch][i]
            }
            fft(fftWork, inverse = false)

            // Store current block spectrum in FDL
            System.arraycopy(fftWork, 0, fdl[ch][fdlHead], 0, fftWork.size)

            // Partitioned complex multiply-accumulate
            accumSpectrum.fill(0f)
            val irCh = localIr[ch]
            val fdlCh = fdl[ch]
            val fdlSize = fdlCh.size
            for (p in 0 until localPartitions) {
                var slot = fdlHead - p
                if (slot < 0) slot += fdlSize
                val x = fdlCh[slot]
                val h = irCh[p]
                var k = 0
                while (k < FFT_SIZE * 2) {
                    val xr = x[k]
                    val xi = x[k + 1]
                    val hr = h[k]
                    val hi = h[k + 1]
                    accumSpectrum[k] += xr * hr - xi * hi
                    accumSpectrum[k + 1] += xr * hi + xi * hr
                    k += 2
                }
            }

            fft(accumSpectrum, inverse = true)

            val tail = overlapTail[ch]
            val outCh = wetOut[ch]
            for (i in 0 until BLOCK_SIZE) {
                outCh[i] = accumSpectrum[i * 2] + tail[i]
                tail[i] = accumSpectrum[(BLOCK_SIZE + i) * 2]
            }
        }

        fdlHead = (fdlHead + 1) % fdl[0].size

        val bal = configProvider().balance.coerceIn(-1f, 1f)
        val leftGain = if (channelCount == 2) (1f - max(0f, bal)).coerceIn(0f, 1f) else 1f
        val rightGain = if (channelCount == 2) (1f + min(0f, bal)).coerceIn(0f, 1f) else 1f

        for (i in 0 until emitCount) {
            for (ch in 0 until channelCount) {
                val panGain = if (ch == 0) leftGain else rightGain
                val mixed = (dryBlock[ch][i] * dryGain + wetOut[ch][i] * wetGain) * panGain
                writeSample(output, mixed)
            }
        }
    }

    private fun readSample(input: ByteBuffer): Float {
        return if (encoding == C.ENCODING_PCM_FLOAT) {
            input.float
        } else {
            input.short.toFloat() / 32768f
        }
    }

    private fun writeSample(output: ByteBuffer, sample: Float) {
        if (encoding == C.ENCODING_PCM_FLOAT) {
            output.putFloat(sample.coerceIn(-1f, 1f))
        } else {
            val pcm = (sample.coerceIn(-1f, 0.9999695f) * 32768f).toInt()
            output.putShort(pcm.coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort())
        }
    }

    private fun allocateBuffers() {
        overlapTail = Array(channelCount) { FloatArray(BLOCK_SIZE) }
        dryBlock = Array(channelCount) { FloatArray(BLOCK_SIZE) }
        fdl = Array(channelCount) { Array(MAX_PARTITIONS) { FloatArray(FFT_SIZE * 2) } }
        blockFill = 0
        fdlHead = 0
    }

    private fun rebuildImpulseIfNeeded(cfg: LoopinDspConfig, force: Boolean) {
        if (sampleRate <= 0 || channelCount !in 1..2) return
        val ambienceStep = (cfg.ambience.coerceIn(0f, 1f) * 6f).roundToInt()
        if (!force && sampleRate == cachedSampleRate && ambienceStep == cachedAmbienceStep) {
            return
        }
        val cacheKey = (sampleRate.toLong() shl 16) or
            (channelCount.toLong() shl 8) or
            ambienceStep.toLong()
        val cached = synchronized(irCache) { irCache[cacheKey] }
        if (cached != null) {
            cachedSampleRate = sampleRate
            cachedAmbienceStep = ambienceStep
            irSpectra = cached
            numPartitions = cached[0].size
            return
        }
        if (force && irSpectra.isEmpty()) {
            val built = buildIrSpectra(sampleRate, channelCount, ambienceStep)
            synchronized(irCache) { irCache[cacheKey] = built }
            cachedSampleRate = sampleRate
            cachedAmbienceStep = ambienceStep
            irSpectra = built
            numPartitions = built[0].size
            return
        }
        if (buildingKey == cacheKey) return
        buildingKey = cacheKey
        val targetRate = sampleRate
        val targetChannels = channelCount
        Thread {
            try {
                val built = buildIrSpectra(targetRate, targetChannels, ambienceStep)
                synchronized(irCache) { irCache[cacheKey] = built }
                if (sampleRate == targetRate && channelCount == targetChannels) {
                    cachedSampleRate = targetRate
                    cachedAmbienceStep = ambienceStep
                    irSpectra = built
                    numPartitions = built[0].size
                }
            } finally {
                if (buildingKey == cacheKey) buildingKey = -1L
            }
        }.start()
    }

    private fun buildIrSpectra(
        targetSampleRate: Int,
        targetChannels: Int,
        ambienceStep: Int,
    ): Array<Array<FloatArray>> {
        val ambience = ambienceStep / 6f
        val rt60 = 0.55f + ambience * 1.35f
        val maxSamples = MAX_PARTITIONS * BLOCK_SIZE
        val irLength = min(maxSamples, (rt60 * targetSampleRate).toInt().coerceAtLeast(BLOCK_SIZE))
        val partitions = ((irLength + BLOCK_SIZE - 1) / BLOCK_SIZE).coerceIn(1, MAX_PARTITIONS)

        val preDelaySamples = ((4f + ambience * 20f) * targetSampleRate / 1000f).toInt()
        val initialCutoffHz = 8500f - ambience * 4200f
        val earlyTapsMs = intArrayOf(7, 13, 19, 29)
        val earlyGains = floatArrayOf(0.55f, 0.42f, 0.30f, 0.22f)
        val localFftWork = FloatArray(FFT_SIZE * 2)

        return Array(targetChannels) { ch ->
            val ir = FloatArray(partitions * BLOCK_SIZE)
            val rng = Random(0x4C4F4F50494E0001L + ch * 7919L)
            var lp = 0f

            for (t in earlyTapsMs.indices) {
                val idx = preDelaySamples + (earlyTapsMs[t] * targetSampleRate / 1000) + ch * 5
                if (idx in ir.indices) {
                    ir[idx] += earlyGains[t] * (if (t % 2 == 0) 1f else -1f)
                }
            }

            for (n in preDelaySamples until irLength) {
                val progress = (n - preDelaySamples).toFloat() / max(1, irLength - preDelaySamples)
                val env = exp(-6.907755f * (n - preDelaySamples).toFloat() / (rt60 * targetSampleRate))
                val noise = (rng.nextFloat() * 2f - 1f) * env
                val cutoff = (initialCutoffHz * (1f - 0.65f * progress)).coerceAtLeast(900f)
                val alpha = (2.0 * PI * cutoff / targetSampleRate).toFloat().coerceIn(0.02f, 0.95f)
                lp += (noise - lp) * alpha
                ir[n] += lp
            }

            var energy = 0.0
            for (s in ir) energy += s * s
            val norm = if (energy > 1e-9) (1.0 / sqrt(energy)).toFloat() else 1f
            for (i in ir.indices) ir[i] *= norm

            Array(partitions) { p ->
                localFftWork.fill(0f)
                val offset = p * BLOCK_SIZE
                for (i in 0 until BLOCK_SIZE) {
                    localFftWork[i * 2] = ir[offset + i]
                }
                fft(localFftWork, inverse = false)
                localFftWork.copyOf()
            }
        }
    }

    /** In-place radix-2 Cooley-Tukey FFT on interleaved [re, im] pairs of length [FFT_SIZE]. */
    private fun fft(data: FloatArray, inverse: Boolean) {
        val n = FFT_SIZE
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j xor bit
            if (i < j) {
                val i2 = i * 2
                val j2 = j * 2
                val tr = data[i2]
                val ti = data[i2 + 1]
                data[i2] = data[j2]
                data[i2 + 1] = data[j2 + 1]
                data[j2] = tr
                data[j2 + 1] = ti
            }
        }

        val dir = if (inverse) 1.0 else -1.0
        var len = 2
        while (len <= n) {
            val half = len shr 1
            val angle = dir * 2.0 * PI / len
            val wLenR = cos(angle).toFloat()
            val wLenI = sin(angle).toFloat()
            var i = 0
            while (i < n) {
                var wr = 1f
                var wi = 0f
                for (k in 0 until half) {
                    val uIdx = (i + k) * 2
                    val vIdx = (i + k + half) * 2
                    val vr = data[vIdx] * wr - data[vIdx + 1] * wi
                    val vi = data[vIdx] * wi + data[vIdx + 1] * wr
                    val ur = data[uIdx]
                    val ui = data[uIdx + 1]
                    data[uIdx] = ur + vr
                    data[uIdx + 1] = ui + vi
                    data[vIdx] = ur - vr
                    data[vIdx + 1] = ui - vi
                    val nextWr = wr * wLenR - wi * wLenI
                    wi = wr * wLenI + wi * wLenR
                    wr = nextWr
                }
                i += len
            }
            len = len shl 1
        }

        if (inverse) {
            val invN = 1f / n
            for (k in data.indices) {
                data[k] *= invN
            }
        }
    }

    override fun onFlush() {
        super.onFlush()
        fdl.forEach { ch -> ch.forEach { it.fill(0f) } }
        overlapTail.forEach { it.fill(0f) }
        dryBlock.forEach { it.fill(0f) }
        fdlHead = 0
        blockFill = 0
    }

    override fun onReset() {
        super.onReset()
        sampleRate = 0
        channelCount = 0
        encoding = C.ENCODING_INVALID
        cachedSampleRate = 0
        cachedAmbienceStep = -1
        numPartitions = 0
        irSpectra = emptyArray()
        fdl = emptyArray()
        overlapTail = emptyArray()
        dryBlock = emptyArray()
        fdlHead = 0
        blockFill = 0
    }
}
