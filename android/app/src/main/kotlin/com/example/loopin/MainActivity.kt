package com.example.loopin

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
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
import android.media.audiofx.EnvironmentalReverb
import android.media.audiofx.PresetReverb
import android.media.audiofx.Virtualizer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.example.loopin.audio.LoopinDspConfig
import com.example.loopin.audio.LoopinNativeAudioEngine
import com.ryanheise.audioservice.AudioServiceActivity

@androidx.media3.common.util.UnstableApi
class MainActivity : AudioServiceActivity() {
    private val audioEffectsChannel = "com.example.loopin/audio_effects"
    private val nativeAudioChannel = "com.example.loopin/native_audio"
    private val audioOutputChannel = "com.example.loopin/audio_output"
    private val originIslandChannel = "com.example.loopin/origin_island"
    private val homeWidgetsChannel = "com.example.loopin/home_widgets"
    private val syncNetworkChannel = "com.example.loopin/sync_network"
    private val externalLinksChannel = "com.example.loopin/external_links"
    private val notificationsChannel = "com.example.loopin/notifications"
    private val downloadsChannel = "com.example.loopin/downloads"
    private val comebackPermissionCode = 4103
    private val audioReadPermissionCode = 4104
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var pendingAudioReadPermissionResult: MethodChannel.Result? = null
    private var syncMulticastLock: WifiManager.MulticastLock? = null
    private val notificationRequestCode = 4102
    private val systemAudioChannel = "com.example.loopin/system_audio"
    private val systemAudioEvents = "com.example.loopin/system_audio_events"
    private val systemAudioRequestCode = 8841
    private val systemAudioPermissionCode = 8842
    private var pendingSystemAudioResult: MethodChannel.Result? = null
    private var pcmTrack: AudioTrack? = null
    private var equalizer: Equalizer? = null
    private var dynamics: DynamicsProcessing? = null
    private var environmentalReverb: EnvironmentalReverb? = null
    private var presetReverb: PresetReverb? = null
    private var virtualizer: Virtualizer? = null
    private var effectSessionId: Int = 0
    private var dynamicsSessionId: Int = 0
    private var notificationsMethodChannel: MethodChannel? = null
    private var pendingNotificationSongJson: String? = null
    private var nativeAudioEngine: LoopinNativeAudioEngine? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        captureNotificationSong(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val songJson = intent.getStringExtra(ComebackNotificationReceiver.EXTRA_SONG_JSON)
        if (!songJson.isNullOrBlank()) {
            pendingNotificationSongJson = songJson
            notificationsMethodChannel?.invokeMethod("onSongTapped", songJson)
        }
    }

    private fun captureNotificationSong(launchIntent: Intent?) {
        val songJson = launchIntent?.getStringExtra(ComebackNotificationReceiver.EXTRA_SONG_JSON)
        if (!songJson.isNullOrBlank()) {
            pendingNotificationSongJson = songJson
        }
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
                            val builder = AudioTrack.Builder()
                                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                                .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                                .setBufferSizeInBytes(maxOf(min * 2, 2560)).setTransferMode(AudioTrack.MODE_STREAM)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                            }
                            pcmTrack = builder.build()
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
                "getSystemVolume" -> {
                    val audioManager = getSystemService(AUDIO_SERVICE) as AudioManager
                    val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    val cur = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                    result.success(cur.toDouble() / max.toDouble())
                }
                "setSystemVolume" -> {
                    val audioManager = getSystemService(AUDIO_SERVICE) as AudioManager
                    val volume = (call.argument<Number>("volume")?.toDouble() ?: 0.5).coerceIn(0.0, 1.0)
                    val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    val target = kotlin.math.round(volume * max).toInt().coerceIn(0, max)
                    audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                    result.success(target.toDouble() / max.toDouble())
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioEffectsChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "apply" -> applyAudioEffects(call, result)
                "setBalance" -> applyAudioBalance(call, result)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, nativeAudioChannel).setMethodCallHandler { call, result ->
            val engine = nativeAudioEngine ?: LoopinNativeAudioEngine(applicationContext).also {
                nativeAudioEngine = it
            }
            when (call.method) {
                "setReverb" -> {
                    val wetMix = (call.argument<Number>("wetMix")?.toFloat() ?: 0f).coerceIn(0f, 1f)
                    val roomSize = (call.argument<Number>("roomSize")?.toFloat() ?: 0.62f).coerceIn(0f, 0.95f)
                    val damping = (call.argument<Number>("damping")?.toFloat() ?: 0.28f).coerceIn(0.02f, 0.95f)
                    val ambience = (call.argument<Number>("ambience")?.toFloat() ?: 0f).coerceIn(0f, 1f)
                    engine.setReverb(wetMix, roomSize, damping, ambience)
                    result.success(null)
                }
                "setBalance" -> {
                    val balance = (call.argument<Number>("balance")?.toFloat() ?: 0f).coerceIn(-1f, 1f)
                    engine.setBalance(balance)
                    result.success(null)
                }
                "setEq" -> {
                    val enabled = call.argument<Boolean>("equalizerEnabled") ?: false
                    val intensity = (call.argument<Number>("eqIntensity")?.toFloat() ?: 0f).coerceIn(0f, 1f)
                    val rawBands = call.argument<Map<*, *>>("bands") ?: emptyMap<Any?, Any?>()
                    val bandsDb = mutableMapOf<Float, Float>()
                    for ((k, v) in rawBands) {
                        val freq = k?.toString()?.toFloatOrNull() ?: continue
                        val db = (v as? Number)?.toFloat() ?: continue
                        bandsDb[freq] = db
                    }
                    engine.setEq(enabled, intensity, bandsDb)
                    result.success(null)
                }
                "setSpatialActive" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    engine.setSpatialActive(active)
                    result.success(null)
                }
                "setQueue" -> {
                    val urls = call.argument<List<*>>("urls")?.mapNotNull { it?.toString() }.orEmpty()
                    val startIndex = call.argument<Number>("startIndex")?.toInt() ?: 0
                    val startPositionMs = call.argument<Number>("startPositionMs")?.toLong() ?: 0L
                    val autoPlay = call.argument<Boolean>("autoPlay") ?: true
                    engine.setQueue(urls, startIndex, startPositionMs, autoPlay)
                    result.success(null)
                }
                "play" -> { engine.play(); result.success(null) }
                "pause" -> { engine.pause(); result.success(null) }
                "seek" -> {
                    val posMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    val index = call.argument<Number>("index")?.toInt()
                    engine.seek(posMs, index)
                    result.success(null)
                }
                "setSpeed" -> {
                    val speed = call.argument<Number>("speed")?.toFloat() ?: 1f
                    engine.setSpeed(speed)
                    result.success(null)
                }
                "setVolume" -> {
                    val volume = call.argument<Number>("volume")?.toFloat() ?: 1f
                    engine.setVolume(volume)
                    result.success(null)
                }
                "crossfadeTo" -> {
                    val url = call.argument<String>("url").orEmpty()
                    val durationMs = call.argument<Number>("durationMs")?.toLong() ?: 1800L
                    val startPositionMs = call.argument<Number>("startPositionMs")?.toLong() ?: 0L
                    engine.crossfadeTo(url, durationMs, startPositionMs)
                    result.success(null)
                }
                "cancelCrossfade" -> {
                    val keepIncoming = call.argument<Boolean>("keepIncoming") ?: false
                    engine.cancelCrossfade(keepIncoming)
                    result.success(null)
                }
                "getState" -> result.success(engine.getState())
                "release" -> {
                    engine.release()
                    nativeAudioEngine = null
                    result.success(null)
                }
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
                        call.argument<String>("artworkUrl").orEmpty(),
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, externalLinksChannel).setMethodCallHandler { call, result ->
            if (call.method == "openUrl") {
                val url = call.argument<String>("url").orEmpty().trim()
                if (url.isEmpty()) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                try {
                    val intent = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url))
                    startActivity(intent)
                    result.success(true)
                } catch (_: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadsChannel).setMethodCallHandler { call, result ->
            if (call.method == "saveToDownloads") {
                val sourcePath = call.argument<String>("sourcePath").orEmpty()
                val fileName = call.argument<String>("fileName").orEmpty().ifBlank { "loopin_track.m4a" }
                val mimeType = call.argument<String>("mimeType").orEmpty().ifBlank { "audio/mp4" }
                if (sourcePath.isEmpty()) {
                    result.error("INVALID_SOURCE", "Missing source file path.", null)
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val sourceFile = java.io.File(sourcePath)
                        if (!sourceFile.exists()) {
                            runOnUiThread { result.error("MISSING_SOURCE", "Downloaded file not found.", null) }
                            return@Thread
                        }
                        var savedUri: String? = null
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            val values = android.content.ContentValues().apply {
                                put(android.provider.MediaStore.Downloads.DISPLAY_NAME, fileName)
                                put(android.provider.MediaStore.Downloads.MIME_TYPE, mimeType)
                                put(android.provider.MediaStore.Downloads.RELATIVE_PATH, android.os.Environment.DIRECTORY_DOWNLOADS)
                                put(android.provider.MediaStore.Downloads.IS_PENDING, 1)
                            }
                            val resolver = contentResolver
                            val uri = resolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                ?: throw IllegalStateException("Could not create Downloads entry.")
                            resolver.openOutputStream(uri)?.use { out ->
                                sourceFile.inputStream().use { input -> input.copyTo(out) }
                            } ?: throw IllegalStateException("Could not open Downloads output stream.")
                            values.clear()
                            values.put(android.provider.MediaStore.Downloads.IS_PENDING, 0)
                            resolver.update(uri, values, null, null)
                            savedUri = uri.toString()
                        } else {
                            @Suppress("DEPRECATION")
                            val downloadsDir = android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_DOWNLOADS)
                            if (!downloadsDir.exists()) downloadsDir.mkdirs()
                            val target = java.io.File(downloadsDir, fileName)
                            sourceFile.inputStream().use { input ->
                                target.outputStream().use { out -> input.copyTo(out) }
                            }
                            savedUri = target.absolutePath
                        }
                        runOnUiThread { result.success(mapOf("fileName" to fileName, "uri" to savedUri)) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("DOWNLOAD_SAVE_FAILED", e.message, null) }
                    }
                }.start()
            } else if (call.method == "requestAudioPermission") {
                val perm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    Manifest.permission.READ_MEDIA_AUDIO
                } else {
                    Manifest.permission.READ_EXTERNAL_STORAGE
                }
                if (checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED) {
                    result.success(true)
                } else if (pendingAudioReadPermissionResult != null) {
                    result.success(false)
                } else {
                    pendingAudioReadPermissionResult = result
                    requestPermissions(arrayOf(perm), audioReadPermissionCode)
                }
            } else if (call.method == "listOfflineAudio") {
                val perm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    Manifest.permission.READ_MEDIA_AUDIO
                } else {
                    Manifest.permission.READ_EXTERNAL_STORAGE
                }
                val hasPermission = checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED
                if (!hasPermission) {
                    result.success(mapOf("hasPermission" to false, "items" to emptyList<Map<String, Any?>>()))
                    return@setMethodCallHandler
                }
                Thread {
                    try {
                        val items = mutableListOf<Map<String, Any?>>()
                        val projection = arrayOf(
                            android.provider.MediaStore.Audio.Media._ID,
                            android.provider.MediaStore.Audio.Media.TITLE,
                            android.provider.MediaStore.Audio.Media.ARTIST,
                            android.provider.MediaStore.Audio.Media.ALBUM,
                            android.provider.MediaStore.Audio.Media.DURATION,
                            android.provider.MediaStore.Audio.Media.DISPLAY_NAME
                        )
                        val selection = "${android.provider.MediaStore.Audio.Media.MIME_TYPE} LIKE 'audio/%'"
                        val sortOrder = "${android.provider.MediaStore.Audio.Media.DATE_ADDED} DESC"
                        contentResolver.query(
                            android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                            projection,
                            selection,
                            null,
                            sortOrder
                        )?.use { cursor ->
                            val idCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media._ID)
                            val titleCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.TITLE)
                            val artistCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.ARTIST)
                            val albumCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.ALBUM)
                            val durationCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.DURATION)
                            val displayCol = cursor.getColumnIndexOrThrow(android.provider.MediaStore.Audio.Media.DISPLAY_NAME)
                            while (cursor.moveToNext()) {
                                val id = cursor.getLong(idCol)
                                val uri = android.content.ContentUris.withAppendedId(
                                    android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                                    id
                                )
                                val rawArtist = cursor.getString(artistCol)?.trim()
                                val cleanArtist = if (rawArtist.isNullOrEmpty() || rawArtist == "<unknown>") "" else rawArtist
                                val durationMs = cursor.getLong(durationCol)
                                items.add(
                                    mapOf(
                                        "id" to "offline:$id",
                                        "uri" to uri.toString(),
                                        "title" to (cursor.getString(titleCol) ?: "Unknown Title"),
                                        "artist" to cleanArtist,
                                        "album" to cursor.getString(albumCol),
                                        "duration" to (durationMs / 1000).toInt(),
                                        "displayName" to (cursor.getString(displayCol) ?: "")
                                    )
                                )
                            }
                        }
                        runOnUiThread {
                            result.success(mapOf("hasPermission" to true, "items" to items))
                        }
                    } catch (e: Exception) {
                        runOnUiThread {
                            result.error("LIST_OFFLINE_FAILED", e.message, null)
                        }
                    }
                }.start()
            } else {
                result.notImplemented()
            }
        }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationsChannel)
        notificationsMethodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        result.success(true)
                    } else if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                        result.success(true)
                    } else if (pendingNotificationPermissionResult != null) {
                        result.success(false)
                    } else {
                        pendingNotificationPermissionResult = result
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), comebackPermissionCode)
                    }
                }
                "hasPermission" -> {
                    val granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                    result.success(granted)
                }
                "scheduleComeback" -> {
                    val slotId = call.argument<Number>("slotId")?.toInt() ?: 5201
                    val triggerAtMs = (call.argument<Number>("triggerAtMs")?.toLong() ?: 0L)
                    val title = call.argument<String>("title") ?: ComebackNotificationReceiver.DEFAULT_TITLE
                    val body = call.argument<String>("body") ?: ComebackNotificationReceiver.DEFAULT_BODY
                    val songJson = call.argument<String>("songJson")
                    ComebackNotificationScheduler.schedule(this, slotId, triggerAtMs, title, body, songJson)
                    result.success(true)
                }
                "scheduleCustom" -> {
                    val slotId = call.argument<Number>("slotId")?.toInt() ?: 6000
                    val triggerAtMs = (call.argument<Number>("triggerAtMs")?.toLong() ?: 0L)
                    val title = call.argument<String>("title") ?: ComebackNotificationReceiver.DEFAULT_TITLE
                    val subtitle = call.argument<String>("subtitle")
                    val details = call.argument<String>("details")
                    val body = subtitle?.takeIf { it.isNotBlank() } ?: details ?: ""
                    val songJson = call.argument<String>("songJson")
                    ComebackNotificationScheduler.schedule(
                        this,
                        slotId,
                        triggerAtMs,
                        title,
                        body,
                        songJson,
                        subtitle = subtitle,
                        details = details
                    )
                    result.success(true)
                }
                "cancelCustom" -> {
                    val slotId = call.argument<Number>("slotId")?.toInt() ?: 6000
                    ComebackNotificationScheduler.cancelCustom(this, slotId)
                    result.success(true)
                }
                "consumePendingSong" -> {
                    val songJson = pendingNotificationSongJson
                    pendingNotificationSongJson = null
                    result.success(songJson)
                }
                "cancelComeback" -> {
                    ComebackNotificationScheduler.cancelAll(this)
                    result.success(true)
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
        if (requestCode == comebackPermissionCode) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            pendingNotificationPermissionResult?.success(granted)
            pendingNotificationPermissionResult = null
            return
        }
        if (requestCode == audioReadPermissionCode) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            pendingAudioReadPermissionResult?.success(granted)
            pendingAudioReadPermissionResult = null
        }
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

    private fun releaseAudioEffects() {
        try { equalizer?.release() } catch (_: Exception) {}
        try { dynamics?.release() } catch (_: Exception) {}
        try { environmentalReverb?.release() } catch (_: Exception) {}
        try { presetReverb?.release() } catch (_: Exception) {}
        try { virtualizer?.release() } catch (_: Exception) {}
        equalizer = null
        dynamics = null
        environmentalReverb = null
        presetReverb = null
        virtualizer = null
        effectSessionId = 0
    }

    private fun applyAudioEffects(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<Int>("sessionId") ?: 0
        if (sessionId <= 0) { result.error("SESSION", "Invalid audio session", null); return }
        try {
            val storedEqEnabled = call.argument<Boolean>("equalizerEnabled") ?: false
            val eqIntensity = (call.argument<Number>("eqIntensity")?.toDouble() ?: 0.0).coerceIn(0.0, 1.0)
            val bands = call.argument<Map<String, Any>>("bands") ?: emptyMap()
            val eqEnabled = storedEqEnabled || eqIntensity > 0.001
            val reverbAmount = (call.argument<Number>("reverb")?.toDouble() ?: 0.0).coerceIn(0.0, 1.0)
            val ambienceAmount = (call.argument<Number>("ambience")?.toDouble() ?: 0.0).coerceIn(0.0, 1.0)
            val balance = (call.argument<Number>("balance")?.toDouble() ?: 0.0).coerceIn(-1.0, 1.0)

            val handledByNativePcm = nativeAudioEngine?.ownsSession(sessionId) == true

            val nativeBands = bands.entries.mapNotNull { (k, v) ->
                val freq = k.toFloatOrNull()
                val gain = (v as? Number)?.toFloat()
                if (freq != null && gain != null) freq to gain else null
            }.toMap()
            nativeAudioEngine?.setDspConfig(
                LoopinDspConfig(
                    equalizerEnabled = storedEqEnabled,
                    eqIntensity = eqIntensity.toFloat(),
                    bandsDb = nativeBands,
                    reverbMix = reverbAmount.toFloat(),
                    ambience = ambienceAmount.toFloat(),
                ),
            )

            if (handledByNativePcm) {
                // Media3 PCM processors handle EQ, reverb, and ambience directly;
                // disable platform AudioEffects on this session to prevent double-processing noise.
                try { equalizer?.enabled = false } catch (_: Exception) {}
                try { virtualizer?.enabled = false } catch (_: Exception) {}
                try { environmentalReverb?.enabled = false } catch (_: Exception) {}
                try { presetReverb?.enabled = false } catch (_: Exception) {}
            } else {
                if (effectSessionId != sessionId) {
                    releaseAudioEffects()
                    environmentalReverb = try {
                        EnvironmentalReverb(0, sessionId)
                    } catch (_: Exception) {
                        null
                    }
                    presetReverb = if (environmentalReverb == null) {
                        try {
                            PresetReverb(0, sessionId)
                        } catch (_: Exception) {
                            null
                        }
                    } else {
                        null
                    }
                    virtualizer = try {
                        Virtualizer(0, sessionId)
                    } catch (_: Exception) {
                        null
                    }
                    effectSessionId = sessionId
                }

                if (eqEnabled && equalizer == null) {
                    equalizer = try {
                        Equalizer(0, sessionId)
                    } catch (_: Exception) {
                        null
                    }
                }
                try {
                    equalizer?.let { eq ->
                        eq.enabled = eqEnabled
                        if (eqEnabled) {
                            val range = eq.bandLevelRange
                            for (i in 0 until eq.numberOfBands.toInt()) {
                                val freq = eq.getCenterFreq(i.toShort()).toDouble() / 1000.0
                                val key = bands.keys.minByOrNull { kotlin.math.abs((it.toDoubleOrNull() ?: freq) - freq) }
                                val storedGain = if (storedEqEnabled && key != null) {
                                    (bands[key] as? Number)?.toDouble() ?: 0.0
                                } else 0.0
                                val warmGain = when {
                                    freq < 120.0 -> 6.0 * eqIntensity
                                    freq < 500.0 -> 4.0 * eqIntensity
                                    freq < 1500.0 -> 1.2 * eqIntensity
                                    freq < 6000.0 -> -2.0 * eqIntensity
                                    else -> -4.5 * eqIntensity
                                }
                                val gain = (storedGain + warmGain)
                                    .coerceIn(range[0].toDouble() / 100.0, range[1].toDouble() / 100.0)
                                eq.setBandLevel(i.toShort(), (gain * 100).toInt().toShort())
                            }
                        }
                    }
                } catch (_: Exception) {}

                try {
                    virtualizer?.let { virt ->
                        val active = ambienceAmount > 0.001
                        virt.enabled = active
                        if (active && virt.strengthSupported) {
                            virt.setStrength((ambienceAmount * 1000.0).toInt().coerceIn(0, 1000).toShort())
                        }
                    }
                } catch (_: Exception) {}

                try {
                    environmentalReverb?.let { fx ->
                        val active = reverbAmount > 0.001 || ambienceAmount > 0.001
                        fx.enabled = active
                        if (active) {
                            val levelFactor = maxOf(reverbAmount, ambienceAmount * 0.75)
                            fx.roomLevel = (-2400.0 + levelFactor * 2400.0).toInt().toShort()
                            fx.roomHFLevel = (-1800.0 + ambienceAmount * 1600.0).toInt().toShort()
                            fx.decayTime = (400.0 + reverbAmount * 3200.0 + ambienceAmount * 1000.0).toInt()
                            fx.decayHFRatio = (600.0 + ambienceAmount * 400.0).toInt().toShort()
                            fx.reflectionsLevel = (-2000.0 + levelFactor * 2000.0).toInt().toShort()
                            fx.reflectionsDelay = (15.0 + ambienceAmount * 75.0).toInt()
                            fx.reverbLevel = (-1500.0 + reverbAmount * 3000.0).toInt().toShort()
                            fx.diffusion = (600.0 + ambienceAmount * 400.0).toInt().toShort()
                            fx.density = (600.0 + ambienceAmount * 400.0).toInt().toShort()
                        }
                    }
                    presetReverb?.let { pr ->
                        val combined = maxOf(reverbAmount, ambienceAmount * 0.7)
                        val active = combined > 0.001
                        pr.enabled = active
                        if (active) {
                            pr.preset = when {
                                combined > 0.75 -> PresetReverb.PRESET_LARGEHALL
                                combined > 0.45 -> PresetReverb.PRESET_MEDIUMHALL
                                combined > 0.2 -> PresetReverb.PRESET_MEDIUMROOM
                                else -> PresetReverb.PRESET_SMALLROOM
                            }
                        }
                    }
                } catch (_: Exception) {}
            }
            applyBalanceToSession(sessionId, balance, keepEnabled = false)
            result.success(null)
        } catch (e: Exception) {
            result.error("AUDIO_EFFECT", e.message, null)
        }
    }

    private fun applyAudioBalance(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        try {
            val sessionId = (call.argument<Number>("sessionId") ?: 0).toInt()
            if (sessionId <= 0) {
                result.success(null)
                return
            }
            val balance = ((call.argument<Number>("balance") ?: 0.0).toDouble()).coerceIn(-1.0, 1.0)
            applyBalanceToSession(sessionId, balance, keepEnabled = true)
            result.success(null)
        } catch (e: Exception) {
            result.error("AUDIO_BALANCE", e.message, null)
        }
    }

    private fun applyBalanceToSession(sessionId: Int, balance: Double, keepEnabled: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        try {
            if (sessionId != dynamicsSessionId && dynamics != null) {
                try { dynamics?.release() } catch (_: Exception) {}
                dynamics = null
            }
            val shouldEnable = keepEnabled || kotlin.math.abs(balance) > 0.01
            if (!shouldEnable) {
                try { dynamics?.release() } catch (_: Exception) {}
                dynamics = null
                dynamicsSessionId = 0
                return
            }
            if (dynamics == null) {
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
                dynamicsSessionId = sessionId
            }
            dynamics?.let { d ->
                if (d.enabled != shouldEnable) {
                    d.enabled = shouldEnable
                }
                if (shouldEnable) {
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
                }
            }
        } catch (_: Exception) {
            // DynamicsProcessing can throw or destabilize audio HAL on some Android 9+ devices.
            try { dynamics?.release() } catch (_: Exception) {}
            dynamics = null
        }
    }

    private fun requestOriginIslandNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (!isVivoDevice()) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode)
    }

    override fun onDestroy() {
        releaseAudioEffects()
        if (syncMulticastLock?.isHeld == true) syncMulticastLock?.release()
        syncMulticastLock = null
        nativeAudioEngine?.release()
        nativeAudioEngine = null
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