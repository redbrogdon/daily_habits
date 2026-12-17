package dev.redbrogdon.dailyhabits

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationManagerCompat

/**
 * Single-alarm-per-habit `AlarmManager` scheduler using exact alarms when
 * permitted and falling back gracefully to `setAndAllowWhileIdle` otherwise.
 */
object HabitReminderAlarmScheduler {
    /**
     * Returns whether exact alarms can be scheduled on this Android device
     * (`true` automatically on API < 31; `alarmManager.canScheduleExactAlarms()`
     * on API >= 31).
     */
    fun canScheduleExactAlarms(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return false
        return alarmManager.canScheduleExactAlarms()
    }

    /**
     * Schedules the single next alarm for [habitId] at [triggerAtEpochMs].
     */
    fun scheduleSingleAlarm(
        context: Context,
        habitId: String,
        triggerAtEpochMs: Long,
        triggerKind: String,
    ) {
        if (!HabitReminderIds.isValidHabitId(habitId)) {
            return
        }
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return

        val intent = Intent(context, HabitReminderAlarmReceiver::class.java).apply {
            action = HabitReminderIds.ACTION_FIRE_REMINDER
            putExtra(HabitReminderIds.EXTRA_HABIT_ID, habitId)
            putExtra(HabitReminderIds.EXTRA_TRIGGER_KIND, triggerKind)
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            HabitReminderIds.alarmAndNotificationId(habitId),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        if (canScheduleExactAlarms(context)) {
            try {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtEpochMs,
                    pendingIntent,
                )
                return
            } catch (_: SecurityException) {
                // Exact-alarm permission revoked concurrently -> fall back gracefully.
            }
        }
        alarmManager.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP,
            triggerAtEpochMs,
            pendingIntent,
        )
    }

    /**
     * Cancels any pending `AlarmManager` trigger for [habitId].
     */
    fun cancelAlarm(context: Context, habitId: String) {
        if (!HabitReminderIds.isValidHabitId(habitId)) {
            return
        }
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val intent = Intent(context, HabitReminderAlarmReceiver::class.java).apply {
            action = HabitReminderIds.ACTION_FIRE_REMINDER
        }
        val existing = PendingIntent.getBroadcast(
            context,
            HabitReminderIds.alarmAndNotificationId(habitId),
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (existing != null) {
            alarmManager.cancel(existing)
            existing.cancel()
        }
    }

    /**
     * Schedules the single daily end-of-day reminder alarm at [triggerAtEpochMs].
     */
    fun scheduleEndOfDayAlarm(
        context: Context,
        triggerAtEpochMs: Long,
    ) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return

        val intent = Intent(context, HabitReminderAlarmReceiver::class.java).apply {
            action = HabitReminderIds.ACTION_FIRE_END_OF_DAY_REMINDER
        }
        val pendingIntent = PendingIntent.getBroadcast(
            context,
            HabitReminderIds.END_OF_DAY_ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        if (canScheduleExactAlarms(context)) {
            try {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtEpochMs,
                    pendingIntent,
                )
                return
            } catch (_: SecurityException) {
                // Exact-alarm permission revoked concurrently -> fall back gracefully.
            }
        }
        alarmManager.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP,
            triggerAtEpochMs,
            pendingIntent,
        )
    }

    /**
     * Cancels any pending `AlarmManager` trigger for the daily end-of-day reminder.
     */
    fun cancelEndOfDayAlarm(context: Context) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val intent = Intent(context, HabitReminderAlarmReceiver::class.java).apply {
            action = HabitReminderIds.ACTION_FIRE_END_OF_DAY_REMINDER
        }
        val existing = PendingIntent.getBroadcast(
            context,
            HabitReminderIds.END_OF_DAY_ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (existing != null) {
            alarmManager.cancel(existing)
            existing.cancel()
        }
    }

    /**
     * Re-arms a single alarm for every active habit stored in
     * [HabitReminderStore] and the optional daily end-of-day reminder (used
     * after boot, package replace, timezone/time change, or exact-alarm
     * permission toggle).
     */
    fun rescheduleAllStoredHabits(
        context: Context,
        nowEpochMs: Long = System.currentTimeMillis(),
    ) {
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
            return
        }
        val habits = HabitReminderStore.getAllHabits(context)
        for (record in habits) {
            val next = HabitReminderScheduleMath.computeNextAlarmTrigger(
                record = record,
                nowEpochMs = nowEpochMs,
                rearmIfPastToday = false,
            )
            scheduleSingleAlarm(
                context = context,
                habitId = record.id,
                triggerAtEpochMs = next.triggerAtEpochMs,
                triggerKind = next.triggerKind,
            )
        }
        val endOfDay = HabitReminderStore.getEndOfDayReminder(context)
        if (endOfDay != null) {
            val eodHabits = HabitReminderStore.getEodHabits(context)
            val nextTriggerEpochMs =
                HabitReminderScheduleMath.computeNextEndOfDayTriggerEpochMs(
                    hour = endOfDay.hour,
                    minute = endOfDay.minute,
                    nowEpochMs = nowEpochMs,
                    eodHabits = eodHabits,
                )
            if (nextTriggerEpochMs != null) {
                scheduleEndOfDayAlarm(
                    context = context,
                    triggerAtEpochMs = nextTriggerEpochMs,
                )
            } else {
                cancelEndOfDayAlarm(context)
            }
        } else {
            cancelEndOfDayAlarm(context)
        }
    }
}
