package com.example.daily_habits

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Manages Android notification channel v2 (`daily_habits_reminders_v2`,
 * `IMPORTANCE_HIGH`, explicit double-pulse vibration `[0, 250, 150, 250]` ms),
 * deletes legacy channel `daily_habits_reminders`, and posts/cancels single-slot
 * habit reminder notifications with exact 3 actions (`"Done"`, `"Skipped"`,
 * `"Snooze"`).
 */
object HabitReminderNotifier {
    /** Legacy Android channel ID deleted during upgrade to v2. */
    const val LEGACY_CHANNEL_ID = "daily_habits_reminders"

    /** Active Android `IMPORTANCE_HIGH` channel ID with sound and vibration. */
    const val CHANNEL_ID = "daily_habits_reminders_v2"
    private const val CHANNEL_NAME = "Habit Reminders"
    private const val CHANNEL_DESCRIPTION =
        "Daily reminders and 5-minute follow-up nudges until completed, skipped, or snoozed."

    private const val DEFAULT_INITIAL_BODY = "Time for your habit check-in."
    private const val DEFAULT_NUDGE_BODY = "Still due — mark done, skip, or snooze 30 min."
    private const val DEFAULT_POST_SNOOZE_BODY = "Snooze ended — time for your habit check-in."

    private val VIBRATION_PATTERN = longArrayOf(0L, 250L, 150L, 250L)

    // Nordic Calm primary Pine accent for the Android notification shade badge.
    private const val NOTIFICATION_ACCENT_COLOR = 0xFF2A5D52.toInt()

    /**
     * Deletes the legacy v1 channel and creates/ensures channel v2 with
     * `IMPORTANCE_HIGH`, default sound, and double-pulse vibration.
     */
    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return

        manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)

        val audioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = CHANNEL_DESCRIPTION
            enableVibration(true)
            vibrationPattern = VIBRATION_PATTERN
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
                audioAttributes,
            )
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    /**
     * Formats the notification body copy for [triggerKind] using optional
     * trimmed habit [note] (mirrors Dart's `formatReminderNotificationBody` 1:1).
     */
    fun formatBody(note: String, triggerKind: String): String {
        val trimmed = note.trim()
        return when (triggerKind) {
            HabitReminderIds.TRIGGER_KIND_NUDGE ->
                if (trimmed.isNotEmpty()) "Still due · $trimmed" else DEFAULT_NUDGE_BODY
            HabitReminderIds.TRIGGER_KIND_POST_SNOOZE ->
                if (trimmed.isNotEmpty()) "Snooze ended · $trimmed" else DEFAULT_POST_SNOOZE_BODY
            else ->
                if (trimmed.isNotEmpty()) trimmed else DEFAULT_INITIAL_BODY
        }
    }

    /**
     * Posts a high-priority heads-up notification for [record] reusing its
     * single deterministic notification ID with `onlyAlertOnce(false)`.
     */
    fun showNotification(
        context: Context,
        record: HabitNativeRecord,
        triggerKind: String,
    ) {
        ensureChannel(context)
        val compatManager = NotificationManagerCompat.from(context)
        if (!compatManager.areNotificationsEnabled()) {
            return
        }

        val body = formatBody(record.note, triggerKind)
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

        val contentIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(HabitReminderIds.EXTRA_HABIT_ID, record.id)
        }
        val contentPendingIntent = PendingIntent.getActivity(
            context,
            HabitReminderIds.contentTapRequestCode(record.id),
            contentIntent,
            pendingFlags,
        )

        val donePendingIntent = buildActionPendingIntent(
            context = context,
            habitId = record.id,
            actionId = HabitReminderIds.ACTION_ID_MARK_DONE,
            requestCode = HabitReminderIds.doneActionRequestCode(record.id),
        )
        val skippedPendingIntent = buildActionPendingIntent(
            context = context,
            habitId = record.id,
            actionId = HabitReminderIds.ACTION_ID_SKIP_TODAY,
            requestCode = HabitReminderIds.skippedActionRequestCode(record.id),
        )
        val snoozePendingIntent = buildActionPendingIntent(
            context = context,
            habitId = record.id,
            actionId = HabitReminderIds.ACTION_ID_SNOOZE,
            requestCode = HabitReminderIds.snoozeActionRequestCode(record.id),
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_daily_habits)
            .setColor(NOTIFICATION_ACCENT_COLOR)
            .setContentTitle(record.title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVibrate(VIBRATION_PATTERN)
            .setDefaults(NotificationCompat.DEFAULT_SOUND or NotificationCompat.DEFAULT_LIGHTS)
            .setOnlyAlertOnce(false)
            .setAutoCancel(true)
            .setContentIntent(contentPendingIntent)
            .addAction(0, "Done", donePendingIntent)
            .addAction(0, "Skipped", skippedPendingIntent)
            .addAction(0, "Snooze", snoozePendingIntent)
            .build()

        try {
            compatManager.notify(HabitReminderIds.alarmAndNotificationId(record.id), notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS revoked concurrently; ignore cleanly.
        }
    }

    /**
     * Posts the single daily end-of-day check-in notification without any
     * interactive action buttons so tapping opens the Today screen directly.
     */
    fun showEndOfDayNotification(context: Context) {
        ensureChannel(context)
        val compatManager = NotificationManagerCompat.from(context)
        if (!compatManager.areNotificationsEnabled()) {
            return
        }

        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val contentIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(HabitReminderIds.EXTRA_HABIT_ID, HabitReminderIds.END_OF_DAY_PAYLOAD)
        }
        val contentPendingIntent = PendingIntent.getActivity(
            context,
            HabitReminderIds.END_OF_DAY_CONTENT_TAP_REQUEST_CODE,
            contentIntent,
            pendingFlags,
        )

        val body = "Make sure you finish recording your habits for the day."
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_daily_habits)
            .setColor(NOTIFICATION_ACCENT_COLOR)
            .setContentTitle("End-of-day check-in")
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVibrate(VIBRATION_PATTERN)
            .setDefaults(NotificationCompat.DEFAULT_SOUND or NotificationCompat.DEFAULT_LIGHTS)
            .setOnlyAlertOnce(false)
            .setAutoCancel(true)
            .setContentIntent(contentPendingIntent)
            .build()

        try {
            compatManager.notify(
                HabitReminderIds.END_OF_DAY_ALARM_AND_NOTIFICATION_ID,
                notification,
            )
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS revoked concurrently; ignore cleanly.
        }
    }

    /**
     * Cancels any active notification currently visible for [habitId].
     */
    fun cancelNotification(context: Context, habitId: String) {
        if (!HabitReminderIds.isValidHabitId(habitId)) {
            return
        }
        NotificationManagerCompat.from(context)
            .cancel(HabitReminderIds.alarmAndNotificationId(habitId))
    }

    /**
     * Cancels any active end-of-day reminder notification.
     */
    fun cancelEndOfDayNotification(context: Context) {
        NotificationManagerCompat.from(context)
            .cancel(HabitReminderIds.END_OF_DAY_ALARM_AND_NOTIFICATION_ID)
    }

    private fun buildActionPendingIntent(
        context: Context,
        habitId: String,
        actionId: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, HabitReminderActionReceiver::class.java).apply {
            action = HabitReminderIds.ACTION_NOTIFICATION_ACTION
            putExtra(HabitReminderIds.EXTRA_HABIT_ID, habitId)
            putExtra(HabitReminderIds.EXTRA_ACTION_ID, actionId)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
