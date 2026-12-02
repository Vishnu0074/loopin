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
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class ComebackNotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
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

        val title = intent.getStringExtra(EXTRA_TITLE) ?: DEFAULT_TITLE
        val body = intent.getStringExtra(EXTRA_BODY) ?: DEFAULT_BODY
        ComebackNotificationScheduler.showNow(context, title, body)
    }

    companion object {
        const val EXTRA_TITLE = "com.example.loopin.COMEBACK_TITLE"
        const val EXTRA_BODY = "com.example.loopin.COMEBACK_BODY"
        const val DEFAULT_TITLE = "Loopin misses you 🎧"
        const val DEFAULT_BODY = "Your next favourite song is waiting for you."
    }
}

object ComebackNotificationScheduler {
    private const val PREFS_NAME = "loopin_comeback_notifications"
    private const val KEY_TRIGGER_AT = "trigger_at_ms"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"
    private const val CHANNEL_ID = "loopin_comeback_channel"
    private const val NOTIFICATION_ID = 5201
    private const val REQUEST_CODE = 5201

    fun schedule(context: Context, triggerAtMs: Long, title: String, body: String) {
        if (triggerAtMs <= System.currentTimeMillis()) return
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putLong(KEY_TRIGGER_AT, triggerAtMs)
            .putString(KEY_TITLE, title)
            .putString(KEY_BODY, body)
            .apply()

        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pendingIntent = buildAlarmIntent(context, title, body)
        alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
    }

    fun cancel(context: Context) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .remove(KEY_TRIGGER_AT)
            .remove(KEY_TITLE)
            .remove(KEY_BODY)
            .apply()

        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        val pendingIntent = buildAlarmIntent(
            context,
            ComebackNotificationReceiver.DEFAULT_TITLE,
            ComebackNotificationReceiver.DEFAULT_BODY
        )
        alarmManager.cancel(pendingIntent)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        nm?.cancel(NOTIFICATION_ID)
    }

    fun rescheduleAfterBoot(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val triggerAt = prefs.getLong(KEY_TRIGGER_AT, 0L)
        if (triggerAt <= System.currentTimeMillis()) return
        val title = prefs.getString(KEY_TITLE, ComebackNotificationReceiver.DEFAULT_TITLE)
            ?: ComebackNotificationReceiver.DEFAULT_TITLE
        val body = prefs.getString(KEY_BODY, ComebackNotificationReceiver.DEFAULT_BODY)
            ?: ComebackNotificationReceiver.DEFAULT_BODY
        schedule(context, triggerAt, title, body)
    }

    fun showNow(context: Context, title: String, body: String) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Daily listening reminders",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Gentle reminders when you haven't opened Loopin today"
            }
            nm.createNotificationChannel(channel)
        }

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            context,
            REQUEST_CODE,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(contentIntent)
            .build()

        nm.notify(NOTIFICATION_ID, notification)
    }

    private fun buildAlarmIntent(context: Context, title: String, body: String): PendingIntent {
        val intent = Intent(context, ComebackNotificationReceiver::class.java).apply {
            putExtra(ComebackNotificationReceiver.EXTRA_TITLE, title)
            putExtra(ComebackNotificationReceiver.EXTRA_BODY, body)
        }
        return PendingIntent.getBroadcast(
            context,
            REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}
