package com.example.loopin.audio

import androidx.media3.common.C
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max

/** Low-cost Schroeder-style reverb for decoded mono/stereo PCM. */
@UnstableApi
class LoopinReverbAudioProcessor : BaseAudioProcessor() {
    @Volatile var wetMix: Float = 0f
        set(value) { field = value.coerceIn(0f, 1f) }
    @Volatile var roomSize: Float = 0.62f
        set(value) { field = value.coerceIn(0f, 0.95f) }
    @Volatile var damping: Float = 0.28f
        set(value) { field = value.coerceIn(0.02f, 0.95f) }

    private var sampleRate = 0
    private var channelCount = 0
    private var encoding = C.ENCODING_INVALID
    private var delayLines: Array<Array<FloatArray>> = emptyArray()
    private var delayIndices: Array<IntArray> = emptyArray()
    private var lowPassState: Array<FloatArray> = emptyArray()

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        val supported = inputAudioFormat.encoding == C.ENCODING_PCM_16BIT ||
            inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT
        if (!supported || inputAudioFormat.channelCount !in 1..2) return AudioProcessor.AudioFormat.NOT_SET
        sampleRate = inputAudioFormat.sampleRate
        channelCount = inputAudioFormat.channelCount
        encoding = inputAudioFormat.encoding
        allocateDelayNetwork()
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        if (!inputBuffer.hasRemaining()) return
        val bytesPerSample = if (encoding == C.ENCODING_PCM_FLOAT) 4 else 2
        val frameSize = bytesPerSample * channelCount
        val frameCount = inputBuffer.remaining() / frameSize
        val output = replaceOutputBuffer(frameCount * frameSize).order(ByteOrder.LITTLE_ENDIAN)
        val input = inputBuffer.order(ByteOrder.LITTLE_ENDIAN)
        if (wetMix <= 0.0001f) {
            output.put(input)
            output.flip()
            return
        }

        repeat(frameCount) {
            repeat(channelCount) { channel ->
                val dry = if (encoding == C.ENCODING_PCM_FLOAT) input.float else input.short.toFloat() / 32768f
                val wet = processSample(channel, dry)
                val mix = wetMix
                val mixed = dry * (1f - mix) + wet * mix
                if (encoding == C.ENCODING_PCM_FLOAT) {
                    output.putFloat(mixed.coerceIn(-1f, 1f))
                } else {
                    val pcm = (mixed.coerceIn(-1f, 0.9999695f) * 32768f).toInt()
                    output.putShort(pcm.coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt()).toShort())
                }
            }
        }
        output.flip()
        inputBuffer.position(inputBuffer.limit())
    }

    private fun processSample(channel: Int, input: Float): Float {
        val lines = delayLines[channel]
        val indices = delayIndices[channel]
        val filters = lowPassState[channel]
        val feedback = roomSize
        val dampingAmount = damping
        var sum = 0f
        for (line in lines.indices) {
            val index = indices[line]
            val delayed = lines[line][index]
            val filtered = filters[line] + (delayed - filters[line]) * dampingAmount
            filters[line] = filtered
            lines[line][index] = input + filtered * feedback
            indices[line] = if (index + 1 == lines[line].size) 0 else index + 1
            sum += delayed
        }
        return (sum * 0.25f).coerceIn(-1f, 1f)
    }

    private fun allocateDelayNetwork() {
        val delaysMs = intArrayOf(29, 37, 41, 43)
        delayLines = Array(channelCount) { channel ->
            Array(delaysMs.size) { line ->
                val stereoOffset = if (channel == 1) line * 7 else 0
                FloatArray(max(1, sampleRate * delaysMs[line] / 1000 + stereoOffset))
            }
        }
        delayIndices = Array(channelCount) { IntArray(delaysMs.size) }
        lowPassState = Array(channelCount) { FloatArray(delaysMs.size) }
    }

    override fun onFlush() {
        super.onFlush()
        resetDelayNetwork()
    }

    override fun onReset() {
        super.onReset()
        sampleRate = 0
        channelCount = 0
        encoding = C.ENCODING_INVALID
        delayLines = emptyArray()
        delayIndices = emptyArray()
        lowPassState = emptyArray()
    }

    private fun resetDelayNetwork() {
        delayLines.forEach { channel -> channel.forEach { it.fill(0f) } }
        delayIndices.forEach { it.fill(0) }
        lowPassState.forEach { it.fill(0f) }
    }
}
