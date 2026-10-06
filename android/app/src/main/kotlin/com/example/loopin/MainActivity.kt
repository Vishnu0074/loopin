package com.example.loopin

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.media.audiofx.Equalizer
import android.media.audiofx.DynamicsProcessing
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity() {
    private val channelName = "com.example.loopin/origin_island"
    private val notificationRequestCode = 4102
    private var equalizer: Equalizer? = null
    private var dynamics: DynamicsProcessing? = null
    private var effectSessionId: Int = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "apply" -> {
                    applyAudioEffects(call, result)
                }

                "requestNotificationPermission" -> {
                    requestOriginIslandNotificationPermission()
                    result.success(null)
                }

                "update" -> {
                    val title = call.argument<String>("title").orEmpty()
                    val artist = call.argument<String>("artist").orEmpty()
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    val durationMs = call.argument<Number>("durationMs")?.toLong() ?: 0L
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false

                    OriginIsland.update(
                        this,
                        title,
                        artist,
                        positionMs,
                        durationMs,
                        isPlaying,
                    )
                    result.success(null)
                }

                "clear" -> {
                    OriginIsland.clear(this)
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }


    private fun applyAudioEffects(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<Int>("sessionId") ?: 0
        if (sessionId <= 0) { result.error("SESSION", "Invalid audio session", null); return }
        try {
            if (effectSessionId != sessionId) {
                equalizer?.release(); dynamics?.release(); equalizer = Equalizer(0, sessionId); effectSessionId = sessionId
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) dynamics = DynamicsProcessing(0, sessionId, null)
            }
            val eq = equalizer ?: return result.success(null)
            val enabled = call.argument<Boolean>("equalizerEnabled") ?: false
            eq.enabled = enabled
            val bands = call.argument<Map<String, Any>>("bands") ?: emptyMap()
            val count = eq.numberOfBands.toInt()
            for (i in 0 until count) {
                val freq = eq.getCenterFreq(i.toShort()).toDouble() / 1000.0
                val key = bands.keys.minByOrNull { kotlin.math.abs((it.toDoubleOrNull() ?: freq) - freq) }
                val gain = if (key == null) 0.0 else (bands[key] as? Number)?.toDouble() ?: 0.0
                val clamped = gain.coerceIn(eq.bandLevelRange[0].toDouble()/100.0, eq.bandLevelRange[1].toDouble()/100.0)
                eq.setBandLevel(i.toShort(), (clamped * 100).toInt().toShort())
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val d = dynamics
                if (d != null && d.channelCount >= 2) {
                    val balance = (call.argument<Number>("balance")?.toDouble() ?: 0.0).coerceIn(-1.0, 1.0)
                    val leftDb = if (balance > 0) (-12.0 * balance).toFloat() else 0f
                    val rightDb = if (balance < 0) (12.0 * balance).toFloat() else 0f
                    d.getChannelByChannelIndex(0).setInputGain(leftDb)
                    d.getChannelByChannelIndex(1).setInputGain(rightDb)
                    d.enabled = true
                }
            }
            result.success(null)
        } catch (e: Exception) { result.error("AUDIO_EFFECT", e.message, null) }
    }

    private fun requestOriginIslandNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (!isVivoDevice()) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationRequestCode,
        )
    }

    override fun onDestroy() {
        equalizer?.release(); dynamics?.release(); equalizer=null; dynamics=null
        super.onDestroy()
    }

    private fun isVivoDevice(): Boolean {
        val brand = Build.BRAND.orEmpty()
        val manufacturer = Build.MANUFACTURER.orEmpty()
        return brand.contains("vivo", ignoreCase = true) ||
            brand.contains("iqoo", ignoreCase = true) ||
            manufacturer.contains("vivo", ignoreCase = true)
    }
}
