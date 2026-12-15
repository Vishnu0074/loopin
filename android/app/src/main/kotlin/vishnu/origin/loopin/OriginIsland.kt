package vishnu.origin.loopin

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.ComponentName
import android.view.KeyEvent
import android.os.SystemClock
import android.app.PendingIntent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.util.LruCache
import android.util.Log
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.ConcurrentHashMap
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper

/**
 * Vivo/iQOO OriginOS 6 Super Island notification adapter.
 *
 * OriginOS 6 dynamically renders Super Island UI from structured
 * notification.superx.* bundles. Unsupported Vivo firmware is intentionally
 * ignored so Loopin does not leave a duplicate silent notification in the shade.
 */
object OriginIsland {
    private const val CHANNEL_ID = "loopin_origin_island_v2"
    private const val NOTIFICATION_TAG = "VIVO_SUPERX_TAG"
    private const val NOTIFICATION_ID = 3001
    private const val SCENE = "TRAIN"
    private const val OP_SHOW = 0
    private const val OP_UPDATE = 1
    private const val OP_END = 2
    private var islandPosted = false
    private var clearGeneration = 0
    private const val ACCENT_COLOR = 0xFFFF4081.toInt()
    private val artworkExecutor = Executors.newSingleThreadExecutor()
    private val pendingArtwork = ConcurrentHashMap.newKeySet<String>()
    private val artworkCache = object : LruCache<String, Bitmap>(16 * 1024) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount / 1024
    }
    @Volatile private var latestMediaId: String = ""


    // The island follows the media session, not the Activity/task lifecycle.
    // Swiping the Flutter UI away must not end an active background playback session.
    private var latestTitle = ""
    private var latestArtist = ""
    private var latestArtwork: Bitmap? = null
    private var latestArtworkUrl = ""
    private var latestPositionMs = 0L
    private var latestDurationMs = 0L
    private var latestPositionUpdatedAt = 0L
    @Volatile private var latestIsPlaying = false
    private val animationHandler = Handler(Looper.getMainLooper())
    private var animationRunnable: Runnable? = null

    fun update(
        context: Context,
        mediaId: String = "",
        title: String,
        artist: String,
        artwork: Bitmap? = null,
        positionMs: Long,
        durationMs: Long,
        isPlaying: Boolean,
        artworkUrl: String = "",
    ) {
        if (!isVivoDevice()) return
        if (!isOriginIslandAvailable(context)) {
            clear(context)
            return
        }

        runCatching {
            clearGeneration++ // Invalidate any delayed cancellation from an earlier session.
            val trackChanged = latestMediaId != mediaId || latestArtworkUrl != artworkUrl
            if (trackChanged) latestArtwork = null
            latestMediaId = mediaId
            latestTitle = title
            latestArtist = artist
            latestArtworkUrl = artworkUrl
            latestPositionMs = positionMs.coerceAtLeast(0L)
            latestDurationMs = durationMs.coerceAtLeast(0L)
            latestPositionUpdatedAt = SystemClock.elapsedRealtime()
            latestIsPlaying = isPlaying
            if (artwork != null) latestArtwork = artwork
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            ensureChannel(manager)
            val sceneRegistered = registerScene(manager, context)
            if (!sceneRegistered) {
                Log.w("LoopinOriginIsland", "OriginOS SuperX scene registration was rejected; posting the standard notification payload anyway.")
            }

            val resolvedArtwork = artwork ?: artworkUrl.takeIf { it.isNotBlank() }?.let {
                artworkCache.get(it)
            }
            if (resolvedArtwork == null && artworkUrl.isNotBlank()) {
                loadArtwork(context.applicationContext, mediaId, title, artist, artworkUrl,
                    positionMs, durationMs, isPlaying)
            }

            if (resolvedArtwork != null) latestArtwork = resolvedArtwork
            val notification = buildMusicNotification(
                context = context,
                mediaId = mediaId,
                title = title,
                artist = artist,
                artwork = resolvedArtwork,
                positionMs = positionMs,
                durationMs = durationMs,
                isPlaying = isPlaying,
            )
            manager.notify(NOTIFICATION_TAG, NOTIFICATION_ID, notification)
            islandPosted = true
            if (isPlaying) startSpectrumAnimation(context.applicationContext)
            else stopSpectrumAnimation()
        }
    }

    fun clear(context: Context) {
        if (!isVivoDevice()) return

        runCatching {
            stopSpectrumAnimation()
            latestMediaId = ""
            latestTitle = ""
            latestArtist = ""
            latestArtwork = null
            latestArtworkUrl = ""
            latestPositionMs = 0L
            latestDurationMs = 0L
            latestIsPlaying = false
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            ensureChannel(manager)

            // Always send END. This state is intentionally not gated by the
            // process-local islandPosted flag: Android may recreate the process
            // after the vendor UI has retained an older SuperX session.
            val generation = ++clearGeneration
            val endNotification = Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_media_play)
                .setOngoing(false)
                .setOnlyAlertOnce(true)
                .setExtras(Bundle().apply {
                    putInt("notification.superx.operation", OP_END)
                    // Keep the carrier notification visible to OriginOS notification processing.
            putBoolean("notification.superx.showNotify", true)
                    putString("notification.superx.scene", SCENE)
                    putInt("notification.superx.changedRecord", Int.MAX_VALUE)
                })
                .build()

            // Let OriginOS consume the END operation before removing its
            // transport notification. Do not cancel untagged media notifications.
            manager.notify(NOTIFICATION_TAG, NOTIFICATION_ID, endNotification)
            islandPosted = false
            Handler(Looper.getMainLooper()).postDelayed({
                if (generation == clearGeneration) {
                    manager.cancel(NOTIFICATION_TAG, NOTIFICATION_ID)
                }
            }, 900L)
        }
    }


    /**
     * Load remote album artwork off the main thread. OriginOS receives the
     * real cover as soon as it is available; repeated progress updates reuse
     * the in-memory bitmap instead of downloading it again.
     */
    private fun loadArtwork(
        context: Context,
        mediaId: String,
        title: String,
        artist: String,
        artworkUrl: String,
        positionMs: Long,
        durationMs: Long,
        isPlaying: Boolean,
    ) {
        if (artworkCache.get(artworkUrl) != null || !pendingArtwork.add(artworkUrl)) return
        artworkExecutor.execute {
            var connection: HttpURLConnection? = null
            try {
                connection = (URL(artworkUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 5000
                    readTimeout = 7000
                    instanceFollowRedirects = true
                }
                connection.inputStream.use { stream ->
                    BitmapFactory.decodeStream(stream)?.let { bitmap ->
                        artworkCache.put(artworkUrl, bitmap)
                        if (latestMediaId == mediaId && latestArtworkUrl == artworkUrl) {
                            Handler(Looper.getMainLooper()).post {
                                if (latestMediaId == mediaId && latestArtworkUrl == artworkUrl) {
                                    update(
                                        context = context,
                                        mediaId = mediaId,
                                        title = title,
                                        artist = artist,
                                        artwork = bitmap,
                                        positionMs = positionMs,
                                        durationMs = durationMs,
                                        isPlaying = isPlaying,
                                        artworkUrl = artworkUrl,
                                    )
                                }
                            }
                        }
                    }
                }
            } catch (_: Exception) {
                // Artwork is optional; playback and the media session continue.
            } finally {
                connection?.disconnect()
                pendingArtwork.remove(artworkUrl)
            }
        }
    }

    private fun buildMusicNotification(
        context: Context,
        mediaId: String,
        title: String,
        artist: String,
        artwork: Bitmap?,
        positionMs: Long,
        durationMs: Long,
        isPlaying: Boolean,
    ): Notification {
        val icon = if (artwork != null) {
            Icon.createWithBitmap(artwork)
        } else {
            Icon.createWithResource(context, android.R.drawable.ic_media_play)
        }

        val spectrumIcon = createSpectrumIcon()
        val compactTitle = if (title.length > 28) title.take(27) + "…" else title
        val compactArtist = if (artist.length > 34) artist.take(33) + "…" else artist
        val percent = if (durationMs > 0) {
            ((positionMs.coerceAtLeast(0) * 100L) / durationMs)
                .coerceIn(0L, 100L)
                .toInt()
        } else {
            0
        }
        val progressMode = isPlaying && durationMs > 0 && percent in 1..99
        val content = if (isPlaying) artist else "Paused · $artist"

        val extras = Bundle().apply {
            putInt("notification.superx.operation", if (islandPosted) OP_UPDATE else OP_SHOW)
            // The notification is only a transport for OriginOS. Do not show a
            // duplicate ordinary notification in the notification drawer.
            putBoolean("notification.superx.showNotify", false)
            putInt("notification.superx.template", if (progressMode) 2 else 1)
            putString("notification.superx.scene", SCENE)
            putInt("notification.superx.changedRecord", 0)
            putParcelable("notification.superx.clickResp", PendingIntent.getActivity(
                context,
                NOTIFICATION_ID,
                Intent(context, MainActivity::class.java).apply {
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                },
                PendingIntent.FLAG_UPDATE_CURRENT or if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0,
            ))

            putBundle("notification.superx.baseInfos", Bundle().apply {
                putCharSequence("notification.superx.baseInfos.title", compactTitle)
                putCharSequence("notification.superx.baseInfos.content", content)
                putParcelable("notification.superx.baseInfos.icon", icon)
            })

            putBundle("notification.superx.capsule", Bundle().apply {
                putInt("notification.superx.capsule.state", 1)
                putCharSequence("notification.superx.capsule.content", compactTitle)
                putParcelable("notification.superx.capsule.icon", icon)
            })

            putBundle("notification.superx.infos", Bundle().apply {
                if (progressMode) {
                    putInt("notification.superx.infos.progress", percent)
                    putInt("notification.superx.infos.progressColor", ACCENT_COLOR)
                    putParcelable("notification.superx.infos.indicatorIcon", spectrumIcon)
                    putInt("notification.superx.infos.indicatorLoc", 1)
                } else {
                    putString("notification.superx.infos.describe", title)
                    putString("notification.superx.infos.coreInfo", content)
                    putParcelable("notification.superx.infos.image", icon)
                }
            })

            putBundle("notification.superx.shortInfos", Bundle().apply {
                putString("notification.superx.shortInfos.describeShort", "")
                putString("notification.superx.shortInfos.coreInfoShort", "")
                putParcelable("notification.superx.shortInfos.image", spectrumIcon)
            })

            putBundle("notification.superx.island", Bundle().apply {
                putInt("island.superx.leftTemplate", 1)
                putInt("island.superx.rightTemplate", if (progressMode) 2 else 4)

                putBundle("island.superx.leftInfo", Bundle().apply {
                    putString("island.superx.leftInfo.content", compactTitle)
                    putParcelable("island.superx.leftInfo.icon", icon)
                })

                putBundle("island.superx.rightInfo", Bundle().apply {
                    if (progressMode) {
                        putInt("island.superx.rightInfo.progressValue", percent)
                        putInt("island.superx.rightInfo.progressState", 0)
                        putInt("island.superx.rightInfo.progressColor", ACCENT_COLOR)
                    } else {
                        putString("island.superx.rightInfo.content", content)
                        putParcelable("island.superx.rightInfo.icon", icon)
                    }
                })
            })
        }

        val previous = mediaButtonPendingIntent(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS, 0)
        val toggle = mediaButtonPendingIntent(
            context,
            if (isPlaying) KeyEvent.KEYCODE_MEDIA_PAUSE else KeyEvent.KEYCODE_MEDIA_PLAY,
            1,
        )
        val next = mediaButtonPendingIntent(context, KeyEvent.KEYCODE_MEDIA_NEXT, 2)
        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(compactTitle)
            .setContentText(content)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setExtras(extras)
            .addAction(Notification.Action.Builder(
                Icon.createWithResource(context, android.R.drawable.ic_media_previous),
                "Previous",
                previous,
            ).build())
            .addAction(Notification.Action.Builder(
                Icon.createWithResource(context, if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play),
                if (isPlaying) "Pause" else "Play",
                toggle,
            ).build())
            .addAction(Notification.Action.Builder(
                Icon.createWithResource(context, android.R.drawable.ic_media_next),
                "Next",
                next,
            ).build())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            builder.setStyle(Notification.MediaStyle().setShowActionsInCompactView(0, 1, 2))
        }
        return builder.build()
    }

    private fun mediaButtonPendingIntent(context: Context, keyCode: Int, requestCode: Int): PendingIntent {
        val event = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
            component = ComponentName(context, "com.ryanheise.audioservice.MediaButtonReceiver")
            putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        return PendingIntent.getBroadcast(context, NOTIFICATION_ID + requestCode, event, flags)
    }

    private fun startSpectrumAnimation(context: Context) {
        if (animationRunnable != null) return
        val appContext = context.applicationContext
        val ticker = object : Runnable {
            override fun run() {
                if (!latestIsPlaying || latestTitle.isBlank()) {
                    stopSpectrumAnimation()
                    return
                }
                runCatching {
                    val manager = appContext.getSystemService(NotificationManager::class.java)
                    if (manager != null && isOriginIslandAvailable(appContext)) {
                        val elapsed = (SystemClock.elapsedRealtime() - latestPositionUpdatedAt).coerceAtLeast(0L)
                        val position = (latestPositionMs + elapsed).coerceAtMost(
                            if (latestDurationMs > 0) latestDurationMs else Long.MAX_VALUE,
                        )
                        manager.notify(
                            NOTIFICATION_TAG,
                            NOTIFICATION_ID,
                            buildMusicNotification(
                                appContext,
                                latestMediaId,
                                latestTitle,
                                latestArtist,
                                latestArtwork,
                                position,
                                latestDurationMs,
                                true,
                            ),
                        )
                    }
                }
                animationHandler.postDelayed(this, 650L)
            }
        }
        animationRunnable = ticker
        animationHandler.postDelayed(ticker, 650L)
    }

    private fun stopSpectrumAnimation() {
        animationRunnable?.let(animationHandler::removeCallbacks)
        animationRunnable = null
    }

    private fun createSpectrumIcon(): Bitmap {
        val bitmap = Bitmap.createBitmap(72, 72, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ACCENT_COLOR; strokeWidth = 7f; strokeCap = Paint.Cap.ROUND }
        val levels = intArrayOf(16, 30, 43, 25, 52, 34, 19)
        val phase = ((System.currentTimeMillis() / 350L) % levels.size).toInt()
        for (i in levels.indices) {
            val h = levels[(i + phase) % levels.size].toFloat()
            val x = 9f + i * 9f
            canvas.drawLine(x, 36f - h / 2f, x, 36f + h / 2f, paint)
        }
        return bitmap
    }

    private fun isVivoDevice(): Boolean {
        val brand = Build.BRAND.orEmpty()
        val manufacturer = Build.MANUFACTURER.orEmpty()
        val isVivo = brand.contains("vivo", ignoreCase = true) ||
            brand.contains("iqoo", ignoreCase = true) ||
            manufacturer.contains("vivo", ignoreCase = true)
        return isVivo
    }

    private fun isOriginIslandAvailable(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isOriginOsDevice()) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        if (Build.VERSION.SDK_INT >= 33 && !manager.areNotificationsEnabled()) {
            return false
        }
        return true
    }

    /**
     * Funtouch OS also runs on Vivo hardware but does not expose Origin Island.
     * Posting the carrier notification there only creates a silent duplicate.
     * System properties are vendor-private, so read them defensively.
     */
    private fun isOriginOsDevice(): Boolean {
        // ro.vivo.os.version is numeric on some releases (for example 7.0).
        // The display ID is the property that normally contains "OriginOS 6".
        val properties = listOf(
            "ro.vivo.os.build.display.id",
            "ro.vivo.os.name",
            "ro.vivo.os.version",
        )
        val values = properties.mapNotNull { key ->
            runCatching {
                val systemProperties = Class.forName("android.os.SystemProperties")
                systemProperties.getMethod("get", String::class.java)
                    .invoke(null, key) as? String
            }.getOrNull()?.takeIf { it.isNotBlank() }
        }
        val detected = values.any { it.contains("originos", ignoreCase = true) }
        Log.i("LoopinOriginIsland", "OriginOS detection: detected=$detected properties=$values")
        return detected
    }

    private fun ensureChannel(manager: NotificationManager) {
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Loopin Origin Island",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Playback information for Vivo/iQOO Origin Island."
                setShowBadge(false)
                setSound(null, null)
                enableVibration(false)
            },
        )
    }

    private fun registerScene(manager: NotificationManager, context: Context): Boolean {
        return runCatching {
            val method = NotificationManager::class.java.getMethod(
                "setSuperXInfosSceneList",
                MutableList::class.java,
                MutableList::class.java,
                MutableList::class.java,
                MutableList::class.java,
            )
            method.invoke(
                manager,
                arrayListOf(SCENE),
                arrayListOf("true"),
                arrayListOf(context.packageName),
                arrayListOf("true"),
            )
            Log.i("LoopinOriginIsland", "Requested SuperX scene registration for " + context.packageName)
            true
        }.onFailure { error ->
            // Some OriginOS builds restrict this hidden API by package allow-list.
            Log.w("LoopinOriginIsland", "SuperX scene registration unavailable for " + context.packageName, error)
        }.getOrDefault(false)
    }
}
