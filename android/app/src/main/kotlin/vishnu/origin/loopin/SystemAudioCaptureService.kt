package vishnu.origin.loopin

import android.app.*
import android.content.Context
import android.content.Intent
import android.media.*
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.os.Process
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel
import java.util.concurrent.atomic.AtomicBoolean

class SystemAudioCaptureService : Service() {
    companion object {
        const val ACTION_START = "com.example.loopin.START_SYSTEM_AUDIO"
        const val EXTRA_RESULT_CODE = "result_code"
        const val EXTRA_RESULT_DATA = "result_data"
        @Volatile var eventSink: EventChannel.EventSink? = null
    }
    private var projection: MediaProjection? = null
    private var recorder: AudioRecord? = null
    private var captureThread: Thread? = null
    private val running = AtomicBoolean(false)
    private val sampleRate = 16000
    // 40ms frames at 16kHz mono 16-bit (25 msgs/sec) halve WebSocket & channel overhead.
    private val chunkBytes = 1280
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != ACTION_START) return START_NOT_STICKY
        startForeground(8842, buildNotification())
        val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
        @Suppress("DEPRECATION")
        val data = intent.getParcelableExtra<Intent>(EXTRA_RESULT_DATA)
        if (data == null || resultCode != Activity.RESULT_OK) { stopSelf(); return START_NOT_STICKY }
        try {
            val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            projection = manager.getMediaProjection(resultCode, data)
            projection?.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() { stopCapture() }
            }, null)
            startCapture()
        } catch (e: Exception) { Log.e("LoopinAudioCapture", "Capture failed", e); stopSelf() }
        return START_NOT_STICKY
    }

    private fun buildNotification(): Notification {
        val channelId = "loopin_system_audio"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channelId, "System audio sharing", NotificationManager.IMPORTANCE_LOW).apply {
                    setSound(null, null); enableVibration(false); setShowBadge(false)
                })
        }
        val open = packageManager.getLaunchIntentForPackage(packageName)
        val pending = PendingIntent.getActivity(this, 8842, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, channelId).setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("Loopin is sharing device audio")
            .setContentText("Your room audio is being broadcast. Tap to return to Loopin.")
            .setContentIntent(pending).setOngoing(true).setOnlyAlertOnce(true).build()
    }

    private fun startCapture() {
        val min = AudioRecord.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val config = AudioPlaybackCaptureConfiguration.Builder(projection!!)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build()
        val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(sampleRate).setChannelMask(AudioFormat.CHANNEL_IN_MONO).build()
        recorder = AudioRecord.Builder().setAudioFormat(format)
            .setBufferSizeInBytes(maxOf(min, chunkBytes * 2))
            .setAudioPlaybackCaptureConfig(config).build()
        if (recorder?.state != AudioRecord.STATE_INITIALIZED) throw IllegalStateException("Audio capture could not be initialized")
        recorder?.startRecording(); running.set(true)
        captureThread = Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
            val buffer = ByteArray(chunkBytes)
            while (running.get()) {
                val count = recorder?.read(buffer, 0, buffer.size, AudioRecord.READ_BLOCKING) ?: -1
                if (count > 0) {
                    val frame = buffer.copyOf(count)
                    mainHandler.post { eventSink?.success(frame) }
                }
                else if (count < 0) { Log.w("LoopinAudioCapture", "AudioRecord read error: $count"); break }
            }
            stopSelf()
        }, "LoopinSystemAudioCapture").apply { start() }
    }

    private fun stopCapture() {
        if (!running.getAndSet(false)) return
        try { recorder?.stop() } catch (_: Exception) {}
        recorder?.release(); recorder = null
        projection?.stop(); projection = null
        captureThread = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
    override fun onDestroy() { stopCapture(); super.onDestroy() }
    override fun onBind(intent: Intent?): IBinder? = null
}
