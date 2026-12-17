package dev.redbrogdon.dailyhabits

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Unexported `BroadcastReceiver` invoked by Android's `AlarmManager` when a
 * habit's single reminder/nudge/post-snooze alarm fires.
 *
 * Checks live resolved/snooze state in [HabitReminderStore], posts a heads-up
 * vibrating notification if still due today, and chains the single next alarm
 * (`+5m` today or next scheduled day).
 */
class HabitReminderAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) {
            return
        }
        when (intent.action) {
            HabitReminderIds.ACTION_FIRE_END_OF_DAY_REMINDER -> {
                handleEndOfDayAlarm(context)
                return
            }
            HabitReminderIds.ACTION_FIRE_REMINDER -> {
                // Handled below.
            }
            else -> return
        }
        val habitId = intent.getStringExtra(HabitReminderIds.EXTRA_HABIT_ID)
        if (!HabitReminderIds.isValidHabitId(habitId) || habitId == null) {
            return
        }

        val record = HabitReminderStore.getHabit(context, habitId)
        if (record == null) {
            HabitReminderAlarmScheduler.cancelAlarm(context, habitId)
            return
        }

        val rawKind = intent.getStringExtra(HabitReminderIds.EXTRA_TRIGGER_KIND)
        val scheduledKind = when (rawKind) {
            HabitReminderIds.TRIGGER_KIND_INITIAL,
            HabitReminderIds.TRIGGER_KIND_NUDGE,
            HabitReminderIds.TRIGGER_KIND_POST_SNOOZE,
            -> rawKind
            else -> HabitReminderIds.TRIGGER_KIND_INITIAL
        }

        val nowEpochMs = System.currentTimeMillis()
        val decision = HabitReminderScheduleMath.evaluateAlarmFire(
            record = record,
            nowEpochMs = nowEpochMs,
            scheduledKind = scheduledKind,
        )

        val updatedRecord = record.copy(
            baseTriggeredDateIso = decision.nextBaseTriggeredDateIso,
            snoozedDateIso = decision.nextSnoozedDateIso,
            snoozedUntilEpochMs = decision.nextSnoozedUntilEpochMs,
        )
        HabitReminderStore.updateHabitRecord(context, updatedRecord)

        if (decision.shouldNotify && decision.notificationKind != null) {
            HabitReminderNotifier.showNotification(
                context = context,
                record = updatedRecord,
                triggerKind = decision.notificationKind,
            )
        }

        HabitReminderAlarmScheduler.scheduleSingleAlarm(
            context = context,
            habitId = updatedRecord.id,
            triggerAtEpochMs = decision.nextTrigger.triggerAtEpochMs,
            triggerKind = decision.nextTrigger.triggerKind,
        )
    }

    private fun handleEndOfDayAlarm(context: Context) {
        val config = HabitReminderStore.getEndOfDayReminder(context)
        if (config == null) {
            HabitReminderAlarmScheduler.cancelEndOfDayAlarm(context)
            HabitReminderNotifier.cancelEndOfDayNotification(context)
            return
        }
        val nowEpochMs = System.currentTimeMillis()
        val today = HabitReminderScheduleMath.localDateOf(nowEpochMs)
        val eodHabits = HabitReminderStore.getEodHabits(context)
        val hasUnresolvedToday = HabitReminderScheduleMath.hasUnresolvedHabitOnDate(
            eodHabits = eodHabits,
            date = today,
        )
        val decision = HabitReminderScheduleMath.evaluateEndOfDayAlarmFire(
            hour = config.hour,
            minute = config.minute,
            nowEpochMs = nowEpochMs,
            hasUnresolvedToday = hasUnresolvedToday,
            eodHabits = eodHabits,
        )
        if (decision.shouldNotify) {
            HabitReminderNotifier.showEndOfDayNotification(context)
        }
        val nextTriggerEpochMs = decision.nextTriggerEpochMs
        if (nextTriggerEpochMs != null) {
            HabitReminderAlarmScheduler.scheduleEndOfDayAlarm(
                context = context,
                triggerAtEpochMs = nextTriggerEpochMs,
            )
        } else {
            HabitReminderAlarmScheduler.cancelEndOfDayAlarm(context)
        }
    }
}
