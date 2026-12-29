package com.example.loopin

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import java.util.Calendar
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class ComebackNotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action in setOf(
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED,
                Intent.ACTION_MY_PACKAGE_REPLACED
            )) {
            ComebackNotificationScheduler.rescheduleAfterBoot(context)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                android.Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return
        }

        val slotId = intent.getIntExtra(EXTRA_SLOT_ID, 5201)
        val title = intent.getStringExtra(EXTRA_TITLE) ?: DEFAULT_TITLE
        val body = intent.getStringExtra(EXTRA_BODY) ?: DEFAULT_BODY
        val subtitle = intent.getStringExtra(EXTRA_SUBTITLE)
        val details = intent.getStringExtra(EXTRA_DETAILS)
        val songJson = intent.getStringExtra(EXTRA_SONG_JSON)
        ComebackNotificationScheduler.showNow(
            context,
            slotId,
            title,
            body,
            songJson,
            subtitle = subtitle,
            details = details
        )
        // Re-arm daily slots immediately after delivery; one-off custom slots
        // clean up their stored metadata.
        ComebackNotificationScheduler.scheduleNextOccurrence(context, slotId)
    }

    companion object {
        const val EXTRA_SLOT_ID = "com.example.loopin.COMEBACK_SLOT_ID"
        const val EXTRA_TITLE = "com.example.loopin.COMEBACK_TITLE"
        const val EXTRA_BODY = "com.example.loopin.COMEBACK_BODY"
        const val EXTRA_SUBTITLE = "com.example.loopin.COMEBACK_SUBTITLE"
        const val EXTRA_DETAILS = "com.example.loopin.COMEBACK_DETAILS"
        const val EXTRA_SONG_JSON = "com.example.loopin.COMEBACK_SONG_JSON"
        const val DEFAULT_TITLE = "Loopin misses you 🎧"
        const val DEFAULT_BODY = "Your headphones are feeling ignored. Fix that in one tap."
    }
}

object ComebackNotificationScheduler {
    private const val PREFS_NAME = "loopin_comeback_notifications"
    private const val CHANNEL_ID = "loopin_comeback_channel"
    private const val CUSTOM_IDS_KEY = "custom_slot_ids"
    private val SLOT_IDS = intArrayOf(5201, 5202, 5203, 5204)

    fun schedule(
        context: Context,
        slotId: Int,
        triggerAtMs: Long,
        title: String,
        body: String,
        songJson: String? = null,
        subtitle: String? = null,
        details: String? = null
    ) {
        if (triggerAtMs <= System.currentTimeMillis()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val editor = prefs.edit()
            .putLong("trigger_at_ms_$slotId", triggerAtMs)
            .putString("title_$slotId", title)
            .putString("body_$slotId", body)
        if (subtitle != null && subtitle.isNotBlank()) {
            editor.putString("subtitle_$slotId", subtitle)
        } else {
            editor.remove("subtitle_$slotId")
        }
        if (details != null && details.isNotBlank()) {
            editor.putString("details_$slotId", details)
        } else {
            editor.remove("details_$slotId")
        }
        if (songJson != null && songJson.isNotBlank()) {
            editor.putString("song_json_$slotId", songJson)
        } else {
            editor.remove("song_json_$slotId")
        }
        if (slotId !in SLOT_IDS) {
            val customIds = (prefs.getStringSet(CUSTOM_IDS_KEY, emptySet()) ?: emptySet()).toMutableSet()
            customIds.add(slotId.toString())
            editor.putStringSet(CUSTOM_IDS_KEY, customIds)
        }
        editor.apply()

        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pendingIntent = buildAlarmIntent(context, slotId, title, body, songJson, subtitle, details)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && alarmManager.canScheduleExactAlarms()) {
            alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
        } else {
            // Fallback remains independent of Flutter/app lifecycle, although
            // Android may defer inexact alarms under battery restrictions.
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
        }
    }

    fun cancelCustom(context: Context, slotId: Int) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val customIds = (prefs.getStringSet(CUSTOM_IDS_KEY, emptySet()) ?: emptySet()).toMutableSet()
        customIds.remove(slotId.toString())
        prefs.edit()
            .putStringSet(CUSTOM_IDS_KEY, customIds)
            .remove("trigger_at_ms_$slotId")
            .remove("title_$slotId")
            .remove("body_$slotId")
            .remove("subtitle_$slotId")
            .remove("details_$slotId")
            .remove("song_json_$slotId")
            .apply()
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        val pendingIntent = buildAlarmIntent(context, slotId, "", "", null, null, null)
        alarmManager?.cancel(pendingIntent)
        nm?.cancel(slotId)
    }

    fun cancelAll(context: Context) {
        val editor = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        for (slotId in SLOT_IDS) {
            editor.remove("trigger_at_ms_$slotId")
            editor.remove("title_$slotId")
            editor.remove("body_$slotId")
            editor.remove("song_json_$slotId")
            val pendingIntent = buildAlarmIntent(
                context,
                slotId,
                ComebackNotificationReceiver.DEFAULT_TITLE,
                ComebackNotificationReceiver.DEFAULT_BODY,
                null
            )
            alarmManager?.cancel(pendingIntent)
            nm?.cancel(slotId)
        }
        editor.apply()
    }

    fun scheduleNextOccurrence(context: Context, slotId: Int) {
        if (slotId !in SLOT_IDS) {
            cancelCustom(context, slotId)
            return
        }
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val previousTrigger = prefs.getLong("trigger_at_ms_$slotId", 0L)
        if (previousTrigger <= 0L) return
        val title = prefs.getString("title_$slotId", ComebackNotificationReceiver.DEFAULT_TITLE)
            ?: ComebackNotificationReceiver.DEFAULT_TITLE
        val body = prefs.getString("body_$slotId", ComebackNotificationReceiver.DEFAULT_BODY)
            ?: ComebackNotificationReceiver.DEFAULT_BODY
        val songJson = prefs.getString("song_json_$slotId", null)
        val nextTrigger = Calendar.getInstance().apply {
            timeInMillis = previousTrigger
            do {
                add(Calendar.DAY_OF_YEAR, 1)
            } while (timeInMillis <= System.currentTimeMillis())
        }.timeInMillis
        schedule(context, slotId, nextTrigger, title, body, songJson)
    }

    fun rescheduleAfterBoot(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        for (slotId in SLOT_IDS) {
            val triggerAt = prefs.getLong("trigger_at_ms_$slotId", 0L)
            if (triggerAt <= 0L) continue
            if (triggerAt <= now) {
                scheduleNextOccurrence(context, slotId)
                continue
            }
            val title = prefs.getString("title_$slotId", ComebackNotificationReceiver.DEFAULT_TITLE)
                ?: ComebackNotificationReceiver.DEFAULT_TITLE
            val body = prefs.getString("body_$slotId", ComebackNotificationReceiver.DEFAULT_BODY)
                ?: ComebackNotificationReceiver.DEFAULT_BODY
            val songJson = prefs.getString("song_json_$slotId", null)
            schedule(context, slotId, triggerAt, title, body, songJson)
        }
        val customIds = prefs.getStringSet(CUSTOM_IDS_KEY, emptySet()) ?: emptySet()
        for (rawId in customIds.toList()) {
            val slotId = rawId.toIntOrNull() ?: continue
            val triggerAt = prefs.getLong("trigger_at_ms_$slotId", 0L)
            if (triggerAt <= now) {
                cancelCustom(context, slotId)
                continue
            }
            val title = prefs.getString("title_$slotId", ComebackNotificationReceiver.DEFAULT_TITLE)
                ?: ComebackNotificationReceiver.DEFAULT_TITLE
            val body = prefs.getString("body_$slotId", "") ?: ""
            val subtitle = prefs.getString("subtitle_$slotId", null)
            val details = prefs.getString("details_$slotId", null)
            val songJson = prefs.getString("song_json_$slotId", null)
            schedule(context, slotId, triggerAt, title, body, songJson, subtitle, details)
        }
    }

    fun showNow(
        context: Context,
        slotId: Int,
        title: String,
        body: String,
        songJson: String?,
        subtitle: String? = null,
        details: String? = null
    ) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Daily listening reminders",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Daily listening reminders and song suggestions"
            }
            nm.createNotificationChannel(channel)
        }

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (!songJson.isNullOrBlank()) {
                putExtra(ComebackNotificationReceiver.EXTRA_SONG_JSON, songJson)
            }
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            slotId,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val contentLine = if (!subtitle.isNullOrBlank()) subtitle else body
        val bigText = if (!details.isNullOrBlank()) details else contentLine

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(contentLine)
            .setStyle(NotificationCompat.BigTextStyle().bigText(bigText))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(contentIntent)
        if (!subtitle.isNullOrBlank() && !details.isNullOrBlank()) {
            builder.setSubText(subtitle)
        }
        val notification = builder.build()

        nm.notify(slotId, notification)
    }

    private fun buildAlarmIntent(
        context: Context,
        slotId: Int,
        title: String,
        body: String,
        songJson: String?,
        subtitle: String? = null,
        details: String? = null
    ): PendingIntent {
        val intent = Intent(context, ComebackNotificationReceiver::class.java).apply {
            putExtra(ComebackNotificationReceiver.EXTRA_SLOT_ID, slotId)
            putExtra(ComebackNotificationReceiver.EXTRA_TITLE, title)
            putExtra(ComebackNotificationReceiver.EXTRA_BODY, body)
            if (!subtitle.isNullOrBlank()) {
                putExtra(ComebackNotificationReceiver.EXTRA_SUBTITLE, subtitle)
            }
            if (!details.isNullOrBlank()) {
                putExtra(ComebackNotificationReceiver.EXTRA_DETAILS, details)
            }
            if (!songJson.isNullOrBlank()) {
                putExtra(ComebackNotificationReceiver.EXTRA_SONG_JSON, songJson)
            }
        }
        return PendingIntent.getBroadcast(
            context,
            slotId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
