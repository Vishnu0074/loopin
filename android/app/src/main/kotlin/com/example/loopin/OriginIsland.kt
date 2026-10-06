package com.example.loopin

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle

/**
 * Vivo/iQOO OriginOS 6 Super Island notification adapter.
 *
 * OriginOS 6 dynamically renders Super Island UI from structured
 * notification.superx.* bundles. On other Android systems or unsupported
 * firmware, this safely falls back or acts as a silent background notification.
 */
object OriginIsland {
    private const val CHANNEL_ID = "loopin_origin_island"
    private const val NOTIFICATION_ID = 3001
    private const val SCENE = "TRAIN"
    private const val OP_SHOW = 0
    private const val OP_END = 2
    private const val ACCENT_COLOR = 0xFF80CBC4.toInt()

    fun update(
        context: Context,
        mediaId: String = "",
        title: String,
        artist: String,
        artwork: Bitmap? = null,
        positionMs: Long,
        durationMs: Long,
        isPlaying: Boolean,
    ) {
        if (!isSupportedDevice()) return
        if (!isOriginIslandAvailable(context)) return

        runCatching {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            ensureChannel(manager)
            registerScene(manager, context)

            val notification = buildMusicNotification(
                context = context,
                mediaId = mediaId,
                title = title,
                artist = artist,
                artwork = artwork,
                positionMs = positionMs,
                durationMs = durationMs,
                isPlaying = isPlaying,
            )
            manager.notify(NOTIFICATION_ID, notification)
        }
    }

    fun clear(context: Context) {
        if (!isSupportedDevice()) return

        runCatching {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            val endNotification = Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_media_play)
                .setExtras(Bundle().apply {
                    putInt("notification.superx.operation", OP_END)
                })
                .build()
            manager.notify(NOTIFICATION_ID, endNotification)
            manager.cancel(NOTIFICATION_ID)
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
            Icon.createWithResource(context, context.applicationInfo.icon)
        }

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
            putInt("notification.superx.operation", OP_SHOW)
            putBoolean("notification.superx.showNotify", true)
            putInt("notification.superx.template", if (progressMode) 2 else 1)
            putString("notification.superx.scene", SCENE)
            putInt("notification.superx.changedRecord", 0)

            putBundle("notification.superx.baseInfos", Bundle().apply {
                putCharSequence("notification.superx.baseInfos.title", title)
                putCharSequence("notification.superx.baseInfos.content", content)
                putParcelable("notification.superx.baseInfos.icon", icon)
            })

            putBundle("notification.superx.capsule", Bundle().apply {
                putInt("notification.superx.capsule.state", 1)
                putCharSequence("notification.superx.capsule.content", title)
                putParcelable("notification.superx.capsule.icon", icon)
            })

            putBundle("notification.superx.infos", Bundle().apply {
                if (progressMode) {
                    putInt("notification.superx.infos.progress", percent)
                    putInt("notification.superx.infos.progressColor", ACCENT_COLOR)
                    putParcelableArrayList(
                        "notification.superx.infos.nodeIcon",
                        arrayListOf(icon, icon),
                    )
                    putParcelable("notification.superx.infos.indicatorIcon", icon)
                    putInt("notification.superx.infos.indicatorLoc", 1)
                } else {
                    putString("notification.superx.infos.describe", title)
                    putString("notification.superx.infos.coreInfo", content)
                    putParcelable("notification.superx.infos.image", icon)
                }
            })

            putBundle("notification.superx.shortInfos", Bundle().apply {
                putString("notification.superx.shortInfos.describeShort", title)
                putString("notification.superx.shortInfos.coreInfoShort", content)
                putParcelable("notification.superx.shortInfos.image", icon)
            })

            putBundle("notification.superx.island", Bundle().apply {
                putInt("island.superx.leftTemplate", 1)
                putInt("island.superx.rightTemplate", if (progressMode) 2 else 4)

                putBundle("island.superx.leftInfo", Bundle().apply {
                    putString("island.superx.leftInfo.content", title)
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

        return Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(content)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setExtras(extras)
            .build()
    }

    private fun isSupportedDevice(): Boolean {
        val brand = Build.BRAND.orEmpty()
        val manufacturer = Build.MANUFACTURER.orEmpty()
        return brand.contains("vivo", ignoreCase = true) ||
            brand.contains("iqoo", ignoreCase = true) ||
            manufacturer.contains("vivo", ignoreCase = true)
    }

    private fun isOriginIslandAvailable(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        if (Build.VERSION.SDK_INT >= 33 && !manager.areNotificationsEnabled()) {
            return false
        }
        return true
    }

    private fun ensureChannel(manager: NotificationManager) {
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Loopin Origin Island",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Playback information for Vivo/iQOO Origin Island."
                setSound(null, null)
                enableVibration(false)
            },
        )
    }

    private fun registerScene(manager: NotificationManager, context: Context) {
        runCatching {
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
        }
    }
}
