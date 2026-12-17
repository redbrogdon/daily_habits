package dev.redbrogdon.dailyhabits

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Unexported `BroadcastReceiver` re-arming all stored single-slot habit alarms
 * after device reboot, package upgrade, timezone/time changes, or Android 12+
 * exact-alarm permission changes.
 */
class HabitReminderBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (!ALLOWED_ACTIONS.contains(action)) {
            return
        }
        HabitReminderNotifier.ensureChannel(context)
        HabitReminderAlarmScheduler.rescheduleAllStoredHabits(context)
    }

    companion object {
        private val ALLOWED_ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON",
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED,
        )
    }
}
