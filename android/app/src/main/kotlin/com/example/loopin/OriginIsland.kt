package com.example.loopin

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle

/**
 * Vivo/iQOO OriginOS 6 Super Island payload.
 *
 * OriginOS does not expose this as a public SDK. The wire format follows the
 * reverse-engineered notification.superx.* protocol documented by the
 * OriginOS Toolkit project. On other Android devices this remains a normal
 * silent notification and has no effect.
 */
object OriginIsland {
    private const val CHANNEL_ID = "loopin_origin_island"
    private const val NOTIFICATION_ID = 3001
    private const val SCENE = "TRAIN"
    private const val OP_SHOW = 0
    private const val OP_END = 2
    private const val ACCENT = 0xFF80CBC4.toInt()

    fun update(
        context: Context,
        title: String,
        artist: String,
        positionMs: Long,
        durationMs: Long,
        isPlaying: Boolean,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isVivoDevice()) return

        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        ensureChannel(manager, context)

        if (Build.VERSION.SDK_INT >= 33 &&
            !manager.areNotificationsEnabled()
        ) {
            return
        }

        registerScene(manager, context)

        val icon = Icon.createWithResource(context, context.applicationInfo.icon)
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
                    putInt("notification.superx.infos.progressColor", ACCENT)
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
                        putInt("island.superx.rightInfo.progressColor", ACCENT)
                    } else {
                        putString("island.superx.rightInfo.content", content)
                        putParcelable("island.superx.rightInfo.icon", icon)
                    }
                })
            })
        }

        val notification = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setContentText(content)
            .setOngoing(true)
            .setSilent(true)
            .setOnlyAlertOnce(true)
            .setExtras(extras)
            .build()

        runCatching { manager.notify(NOTIFICATION_ID, notification) }
    }

    fun clear(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !isVivoDevice()) return

        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        runCatching {
            val end = Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_media_play)
                .setSilent(true)
                .setExtras(Bundle().apply {
                    putInt("notification.superx.operation", OP_END)
                })
                .build()
            manager.notify(NOTIFICATION_ID, end)
            manager.cancel(NOTIFICATION_ID)
        }
    }

    private fun ensureChannel(manager: NotificationManager, context: Context) {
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

    private fun isVivoDevice(): Boolean {
        val brand = Build.BRAND.orEmpty()
        val manufacturer = Build.MANUFACTURER.orEmpty()
        return brand.contains("vivo", ignoreCase = true) ||
            brand.contains("iqoo", ignoreCase = true) ||
            manufacturer.contains("vivo", ignoreCase = true)
    }
}
