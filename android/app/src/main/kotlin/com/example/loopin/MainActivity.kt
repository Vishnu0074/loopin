package com.example.loopin

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.content.ContentUris
import android.provider.MediaStore
import java.io.File
import android.media.AudioManager
import android.media.projection.MediaProjectionManager
import android.content.Intent
import android.app.Activity
import android.media.AudioTrack
import android.media.AudioFormat
import android.media.AudioAttributes
import io.flutter.plugin.common.EventChannel
import android.net.wifi.WifiManager
import android.media.audiofx.Equalizer
import android.media.audiofx.DynamicsProcessing
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity() {
    private val audioEffectsChannel = "com.example.loopin/audio_effects"
    private val audioOutputChannel = "com.example.loopin/audio_output"
    // private val originIslandChannel = "com.example.loopin/origin_island" // Temporarily disabled.
    private val homeWidgetsChannel = "com.example.loopin/home_widgets"
    private val syncNetworkChannel = "com.example.loopin/sync_network"
    private var syncMulticastLock: WifiManager.MulticastLock? = null
    private val notificationRequestCode = 4102
    private val qaMediaChannel = "com.example.loopin/qa_media"
    private val systemAudioChannel = "com.example.loopin/system_audio"
    private val systemAudioEvents = "com.example.loopin/system_audio_events"
    private val systemAudioRequestCode = 8841
    private val systemAudioPermissionCode = 8842
    private var pendingSystemAudioResult: MethodChannel.Result? = null
    private var pcmTrack: AudioTrack? = null
    private val qaMediaPermissionRequestCode = 7313
    private var pendingQaMediaResult: MethodChannel.Result? = null
    private var pendingQaFullDevice = false
    private var pendingQaLimit = 25
    private var equalizer: Equalizer? = null
    private var dynamics: DynamicsProcessing? = null
    private var effectSessionId: Int = 0

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        // OriginIsland.beginTask(applicationContext) // Temporarily disabled.
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemAudioChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "startCapture" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) result.error("UNSUPPORTED", "System audio capture requires Android 10 or later.", null)
                    else if (pendingSystemAudioResult != null) result.error("BUSY", "A capture permission request is already active.", null)
                    else {
                        pendingSystemAudioResult = result
                        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), systemAudioPermissionCode)
                        } else {
                            requestSystemAudioProjection()
                        }
                    }
                }
                "stopCapture" -> { stopService(Intent(this, SystemAudioCaptureService::class.java)); result.success(null) }
                "playPcm" -> {
                    val bytes = call.arguments as? ByteArray
                    if (bytes == null) { result.error("PCM", "Invalid PCM frame.", null); return@setMethodCallHandler }
                    try {
                        val rate = 16000
                        val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
                        if (pcmTrack == null) {
                            pcmTrack = AudioTrack.Builder()
                                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                                .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                                .setBufferSizeInBytes(maxOf(min * 4, 8192)).setTransferMode(AudioTrack.MODE_STREAM).build()
                            pcmTrack?.play()
                        }
                        pcmTrack?.write(bytes, 0, bytes.size, AudioTrack.WRITE_NON_BLOCKING); result.success(null)
                    } catch (e: Exception) { result.error("PCM_PLAYBACK", e.message, null) }
                }
                "stopPcm" -> { pcmTrack?.pause(); pcmTrack?.flush(); pcmTrack?.release(); pcmTrack = null; result.success(null) }
                else -> result.notImplemented()
            }
        }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, systemAudioEvents).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { SystemAudioCaptureService.eventSink = events }
            override fun onCancel(arguments: Any?) { SystemAudioCaptureService.eventSink = null }
        })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, qaMediaChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "getLatestImages" -> {
                    val fullDevice = call.argument<Boolean>("fullDevice") ?: false
                    val limit = (call.argument<Int>("limit") ?: if (fullDevice) 30 else 25).coerceIn(1, 30)
                    if (!hasQaImagePermission()) {
                        if (pendingQaMediaResult != null) {
                            result.error("PERMISSION_BUSY", "An image permission request is already active.", null)
                        } else {
                            pendingQaMediaResult = result
                            pendingQaFullDevice = fullDevice
                            pendingQaLimit = limit
                            val permissions = if (Build.VERSION.SDK_INT >= 34) {
                                arrayOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
                            } else if (Build.VERSION.SDK_INT >= 33) {
                                arrayOf(Manifest.permission.READ_MEDIA_IMAGES)
                            } else {
                                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
                            }
                            requestPermissions(permissions, qaMediaPermissionRequestCode)
                        }
                    } else {
                        try { result.success(getLatestDeviceImages(fullDevice, limit)) }
                        catch (error: Exception) { result.error("IMAGE_SCAN", error.message, null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, syncNetworkChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquireMulticastLock" -> {
                    try {
                        if (syncMulticastLock?.isHeld != true) {
                            val wifiManager = applicationContext.getSystemService(WIFI_SERVICE) as WifiManager
                            syncMulticastLock = wifiManager.createMulticastLock("loopin-sync-discovery").apply {
                                setReferenceCounted(false)
                                acquire()
                            }
                        }
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("MULTICAST_LOCK", error.message, null)
                    }
                }
                "releaseMulticastLock" -> {
                    if (syncMulticastLock?.isHeld == true) syncMulticastLock?.release()
                    syncMulticastLock = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioOutputChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAvailableOutputs" -> {
                    val audioManager = getSystemService(AUDIO_SERVICE) as AudioManager
                    val supportedTypes = setOf(
                        android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER,
                        android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                        android.media.AudioDeviceInfo.TYPE_BLE_HEADSET,
                        android.media.AudioDeviceInfo.TYPE_BLE_SPEAKER,
                    )
                    val outputs = audioManager
                        .getDevices(AudioManager.GET_DEVICES_OUTPUTS)
                        .filter { it.type in supportedTypes }
                        .mapNotNull { device ->
                            val bluetooth = device.type == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                                device.type == android.media.AudioDeviceInfo.TYPE_BLE_HEADSET ||
                                device.type == android.media.AudioDeviceInfo.TYPE_BLE_SPEAKER
                            val deviceName = if (bluetooth) {
                                device.productName?.toString()?.trim()?.takeIf {
                                    it.isNotBlank() && !it.equals(Build.MODEL, ignoreCase = true)
                                } ?: "Bluetooth device"
                            } else {
                                "Phone speaker"
                            }
                            mapOf(
                                "id" to device.id,
                                "name" to deviceName,
                                "type" to outputTypeName(device.type),
                                "isBluetooth" to bluetooth
                            )
                        }
                    result.success(outputs)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioEffectsChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "apply" -> applyAudioEffects(call, result)
                else -> result.notImplemented()
            }
        }
        /* Origin Island MethodChannel is temporarily disabled.
        //         MethodChannel(flutterEngine.dartExecutor.binaryMessenger, originIslandChannel).setMethodCallHandler { call, result ->
        //             when (call.method) {
        //                 "requestNotificationPermission" -> { requestOriginIslandNotificationPermission(); result.success(null) }
        //                 "update" -> {
        //                     OriginIsland.update(
        //                         this,
        //                         call.argument<String>("mediaId").orEmpty(),
        //                         call.argument<String>("title").orEmpty(),
        //                         call.argument<String>("artist").orEmpty(),
        //                         null,
        //                         call.argument<Number>("positionMs")?.toLong() ?: 0L,
        //                         call.argument<Number>("durationMs")?.toLong() ?: 0L,
        //                         call.argument<Boolean>("isPlaying") ?: false,
        //                         call.argument<String>("artworkUrl").orEmpty(),
        //                     )
        //                     result.success(null)
        //                 }
        //                 "clear" -> { OriginIsland.clear(this); result.success(null) }
        //                 else -> result.notImplemented()
        //             }
        //         }
        */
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


    private fun requestSystemAudioProjection() {
        val manager = getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        startActivityForResult(manager.createScreenCaptureIntent(), systemAudioRequestCode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != systemAudioRequestCode) return
        val callback = pendingSystemAudioResult
        pendingSystemAudioResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            callback?.error("CAPTURE_DENIED", "System audio sharing permission was not granted.", null); return
        }
        try {
            val intent = Intent(this, SystemAudioCaptureService::class.java).apply {
                action = SystemAudioCaptureService.ACTION_START
                putExtra(SystemAudioCaptureService.EXTRA_RESULT_CODE, resultCode)
                putExtra(SystemAudioCaptureService.EXTRA_RESULT_DATA, data)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
            callback?.success(true)
        } catch (e: Exception) { callback?.error("CAPTURE_START", e.message, null) }
    }

    private fun hasQaImagePermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= 33) {
            checkSelfPermission(Manifest.permission.READ_MEDIA_IMAGES) == PackageManager.PERMISSION_GRANTED
        } else {
            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == systemAudioPermissionCode) {
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) requestSystemAudioProjection()
            else {
                pendingSystemAudioResult?.error("RECORD_AUDIO_PERMISSION", "Audio capture permission was denied.", null)
                pendingSystemAudioResult = null
            }
            return
        }
        if (requestCode != qaMediaPermissionRequestCode) return
        val callback = pendingQaMediaResult
        pendingQaMediaResult = null
        if (callback == null) return
        if (!hasQaImagePermission()) {
            callback.error("IMAGE_PERMISSION_DENIED",
                "Choose Allow all photos for Loopin to upload the latest 25 screenshots or 30 newest device images.", null)
            return
        }
        try { callback.success(getLatestDeviceImages(pendingQaFullDevice, pendingQaLimit)) }
        catch (error: Exception) { callback.error("IMAGE_SCAN", error.message, null) }
    }

    private fun getLatestDeviceImages(fullDevice: Boolean, limit: Int): List<Map<String, Any>> {
        val resolver = contentResolver
        val collection = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val projection = mutableListOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.DATE_ADDED,
            MediaStore.Images.Media.DATE_TAKEN,
            MediaStore.Images.Media.MIME_TYPE,
            MediaStore.Images.Media.SIZE
        )
        val selection: String?
        val selectionArgs: Array<String>?
        if (!fullDevice) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                projection.add(MediaStore.Images.Media.RELATIVE_PATH)
                selection = "${MediaStore.Images.Media.RELATIVE_PATH} = ?"
                selectionArgs = arrayOf("DCIM/Screenshots/")
            } else {
                @Suppress("DEPRECATION")
                projection.add(MediaStore.Images.Media.DATA)
                @Suppress("DEPRECATION")
                selection = "${MediaStore.Images.Media.DATA} LIKE ?"
                selectionArgs = arrayOf("/storage/emulated/0/DCIM/Screenshots/%")
            }
        } else {
            selection = null
            selectionArgs = null
        }
        val candidates = mutableListOf<Map<String, Any>>()
        val sortOrder = "${MediaStore.Images.Media.DATE_ADDED} DESC"
        resolver.query(collection, projection.toTypedArray(), selection, selectionArgs, sortOrder)?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val nameColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            val addedColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_ADDED)
            val takenColumn = cursor.getColumnIndex(MediaStore.Images.Media.DATE_TAKEN)
            val mimeColumn = cursor.getColumnIndex(MediaStore.Images.Media.MIME_TYPE)
            val sizeColumn = cursor.getColumnIndex(MediaStore.Images.Media.SIZE)
            while (cursor.moveToNext() && candidates.size < limit) {
                val id = cursor.getLong(idColumn)
                val uri = ContentUris.withAppendedId(collection, id)
                val name = cursor.getString(nameColumn) ?: "image_$id.jpg"
                val addedSeconds = cursor.getLong(addedColumn)
                val takenMillis = if (takenColumn >= 0 && !cursor.isNull(takenColumn)) cursor.getLong(takenColumn) else 0L
                val capturedAt = if (takenMillis > 0) takenMillis else addedSeconds * 1000L
                val mime = if (mimeColumn >= 0) cursor.getString(mimeColumn) ?: "image/jpeg" else "image/jpeg"
                val size = if (sizeColumn >= 0 && !cursor.isNull(sizeColumn)) cursor.getLong(sizeColumn) else 0L
                val cacheRoot = File(cacheDir, "loopin_qa_uploads")
                if (!cacheRoot.exists()) cacheRoot.mkdirs()
                val safeName = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
                val destination = File(cacheRoot, "${System.currentTimeMillis()}_${candidates.size}_$safeName")
                try {
                    val input = resolver.openInputStream(uri) ?: continue
                    input.use { source -> destination.outputStream().use { output -> source.copyTo(output) } }
                    candidates.add(mapOf(
                        "path" to destination.absolutePath,
                        "name" to safeName,
                        "mime_type" to mime,
                        "captured_at" to capturedAt,
                        "size" to if (size > 0) size else destination.length()
                    ))
                } catch (_: Exception) {
                    destination.delete()
                }
            }
        }
        return candidates
    }

    private fun outputTypeName(type: Int): String = when (type) {
        android.media.AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Phone speaker"
        android.media.AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> "Earpiece"
        android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET -> "Wired headphones"
        android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
        android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth audio"
        android.media.AudioDeviceInfo.TYPE_BLE_HEADSET,
        android.media.AudioDeviceInfo.TYPE_BLE_SPEAKER -> "Bluetooth LE audio"
        android.media.AudioDeviceInfo.TYPE_USB_HEADSET -> "USB headset"
        android.media.AudioDeviceInfo.TYPE_HDMI,
        android.media.AudioDeviceInfo.TYPE_HDMI_ARC,
        android.media.AudioDeviceInfo.TYPE_HDMI_EARC -> "HDMI audio"
        else -> "Audio output"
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
                    d.setInputGainbyChannel(0, leftDb)
                    d.setInputGainbyChannel(1, rightDb)
                    d.enabled = true
                }
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("AUDIO_EFFECT", e.message, null)
        }
    }

    /* Origin Island notification permission handling is temporarily disabled.
    private fun requestOriginIslandNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (!isVivoDevice()) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode)
    }
    */

    override fun onDestroy() {
        // Origin Island task cleanup is temporarily disabled.
        // if (isFinishing) OriginIsland.endTask(applicationContext)
        equalizer?.release()
        dynamics?.release()
        if (syncMulticastLock?.isHeld == true) syncMulticastLock?.release()
        syncMulticastLock = null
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