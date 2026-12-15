package vishnu.origin.loopin.audio

import android.content.Context
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink

/** Renderer factory that installs fresh per-player PCM DSP processors in Media3's audio sink. */
@UnstableApi
class LoopinRenderersFactory(
    context: Context,
    private val configProvider: () -> LoopinDspConfig,
) : DefaultRenderersFactory(context) {
    override fun buildAudioSink(
        context: Context,
        enableFloatOutput: Boolean,
        enableAudioOutputPlaybackParams: Boolean,
    ): AudioSink = DefaultAudioSink.Builder(context)
        .setEnableFloatOutput(enableFloatOutput)
        .setEnableAudioOutputPlaybackParameters(enableAudioOutputPlaybackParams)
        .setAudioProcessors(
            arrayOf<AudioProcessor>(
                LoopinEqualizerAudioProcessor(configProvider),
                LoopinReverbAudioProcessor(configProvider),
            ),
        )
        .build()
}
