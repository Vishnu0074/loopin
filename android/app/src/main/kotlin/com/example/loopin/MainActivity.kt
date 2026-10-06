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
    private val audioEffectsChannel = "com.example.loopin/audio_effects"
    private val originIslandChannel = "com.example.loopin/origin_island"
    private val homeWidgetsChannel = "com.example.loopin/home_widgets"
    private val notificationRequestCode = 4102
    private var equalizer: Equalizer? = null
    private var dynamics: DynamicsProcessing? = null
    private var effectSessionId: Int = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioEffectsChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "apply" -> applyAudioEffects(call, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, originIslandChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> { requestOriginIslandNotificationPermission(); result.success(null) }
                "update" -> {
                    OriginIsland.update(
                        this,
                        call.argument<String>("mediaId").orEmpty(),
                        call.argument<String>("title").orEmpty(),
                        call.argument<String>("artist").orEmpty(),
                        null,
                        call.argument<Number>("positionMs")?.toLong() ?: 0L,
                        call.argument<Number>("durationMs")?.toLong() ?: 0L,
                        call.argument<Boolean>("isPlaying") ?: false,
                    )
                    result.success(null)
                }
                "clear" -> { OriginIsland.clear(this); result.success(null) }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, homeWidgetsChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateNowPlaying" -> {
                    val title = call.argument<String>("title") ?: "Nothing Playing"
                    val artist = call.argument<String>("artist") ?: "Tap to open Loopin"
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                    LoopinWidgetManager.updateNowPlaying(this, title, artist, isPlaying)
                    result.success(null)
                }
                "updateStats" -> {
                    val hours = call.argument<Number>("totalPlayedHours")?.toInt() ?: 0
                    val mins = call.argument<Number>("dailyMinutes")?.toInt() ?: 0
                    val streak = call.argument<Number>("listeningStreakDays")?.toInt() ?: 0
                    val topTrack = call.argument<String>("topTrack") ?: "Keep listening on Loopin"
                    val topPlays = call.argument<String>("topPlays") ?: "★"
                    LoopinWidgetManager.updateStats(this, hours, mins, streak, topTrack, topPlays)
                    result.success(null)
                }
                "updateLyrics" -> {
                    val song = call.argument<String>("song") ?: "No Song Playing"
                    val text = call.argument<String>("text") ?: "Play a song with lyrics to see live verses right on your home screen."
                    LoopinWidgetManager.updateLyrics(this, song, text)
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
                equalizer?.release()
                dynamics?.release()
                equalizer = Equalizer(0, sessionId)
                effectSessionId = sessionId
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val builder = DynamicsProcessing.Config.Builder(
                        DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                        2,
                        false,
                        0,
                        false,
                        0,
                        false,
                        0,
                        false
                    )
                    dynamics = DynamicsProcessing(0, sessionId, builder.build())
                    dynamics?.enabled = true
                }
            }
            equalizer?.let { eq ->
                val enabled = call.argument<Boolean>("equalizerEnabled") ?: false
                eq.enabled = enabled
                if (enabled) {
                    val bands = call.argument<Map<String, Any>>("bands") ?: emptyMap()
                    val range = eq.bandLevelRange
                    for (i in 0 until eq.numberOfBands.toInt()) {
                        val freq = eq.getCenterFreq(i.toShort()).toDouble() / 1000.0
                        val key = bands.keys.minByOrNull { kotlin.math.abs((it.toDoubleOrNull() ?: freq) - freq) }
                        val gain = if (key == null) 0.0 else (bands[key] as? Number)?.toDouble() ?: 0.0
                        val clamped = gain.coerceIn(range[0].toDouble() / 100.0, range[1].toDouble() / 100.0)
                        eq.setBandLevel(i.toShort(), (clamped * 100).toInt().toShort())
                    }
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val d = dynamics
                if (d != null) {
                    val balance = (call.argument<Number>("balance")?.toDouble() ?: 0.0).coerceIn(-1.0, 1.0)
                    val leftDb = when {
                        balance <= 0.0 -> 0.0f
                        balance >= 0.98 -> -90.0f
                        else -> (20.0 * kotlin.math.log10(1.0 - balance)).toFloat().coerceIn(-90.0f, 0.0f)
                    }
                    val rightDb = when {
                        balance >= 0.0 -> 0.0f
                        balance <= -0.98 -> -90.0f
                        else -> (20.0 * kotlin.math.log10(1.0 + balance)).toFloat().coerceIn(-90.0f, 0.0f)
                    }
                    d.setInputGainByChannelIndex(0, leftDb)
                    d.setInputGainByChannelIndex(1, rightDb)
                    d.enabled = true
                }
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("AUDIO_EFFECT", e.message, null)
        }
    }

    private fun requestOriginIslandNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (!isVivoDevice()) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode)
    }

    override fun onDestroy() {
        equalizer?.release()
        dynamics?.release()
        equalizer = null
        dynamics = null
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
