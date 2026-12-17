package dev.redbrogdon.dailyhabits

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.time.LocalDate

/**
 * Unexported `BroadcastReceiver` handling `"Done"`, `"Skipped"`, and `"Snooze"`
 * notification action buttons natively in `<10ms` without starting a headless
 * FlutterEngine.
 */
class HabitReminderActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null || intent.action != HabitReminderIds.ACTION_NOTIFICATION_ACTION) {
            return
        }
        val habitId = intent.getStringExtra(HabitReminderIds.EXTRA_HABIT_ID)
        if (!HabitReminderIds.isValidHabitId(habitId) || habitId == null) {
            return
        }
        val actionId = intent.getStringExtra(HabitReminderIds.EXTRA_ACTION_ID)
        if (actionId != HabitReminderIds.ACTION_ID_MARK_DONE &&
            actionId != HabitReminderIds.ACTION_ID_SKIP_TODAY &&
            actionId != HabitReminderIds.ACTION_ID_SNOOZE
        ) {
            return
        }

        // Cancel active notification immediately for instant tactile feedback.
        HabitReminderNotifier.cancelNotification(context, habitId)

        val record = HabitReminderStore.getHabit(context, habitId) ?: return
        val nowEpochMs = System.currentTimeMillis()
        val today = HabitReminderScheduleMath.localDateOf(nowEpochMs)
        val todayIso = today.toString()

        if (actionId == HabitReminderIds.ACTION_ID_SNOOZE) {
            val snoozeDecision = HabitReminderScheduleMath.evaluateSnoozeAction(
                record = record,
                nowEpochMs = nowEpochMs,
            )
            val updated = record.copy(
                baseTriggeredDateIso = snoozeDecision.nextBaseTriggeredDateIso,
                snoozedDateIso = snoozeDecision.nextSnoozedDateIso,
                snoozedUntilEpochMs = snoozeDecision.nextSnoozedUntilEpochMs,
            )
            HabitReminderStore.updateHabitRecord(context, updated)
            HabitReminderAlarmScheduler.scheduleSingleAlarm(
                context = context,
                habitId = updated.id,
                triggerAtEpochMs = snoozeDecision.nextTrigger.triggerAtEpochMs,
                triggerKind = snoozeDecision.nextTrigger.triggerKind,
            )
            return
        }

        // Verify habit is scheduled today before applying "Skipped".
        if (actionId == HabitReminderIds.ACTION_ID_SKIP_TODAY &&
            !HabitReminderScheduleMath.isScheduledOn(record.weekdays, today)
        ) {
            return
        }

        val resolvedRecord = record.copy(
            resolvedDateIso = todayIso,
            snoozedDateIso = null,
            snoozedUntilEpochMs = null,
        )
        HabitReminderStore.updateHabitRecord(context, resolvedRecord)
        HabitReminderStore.markEodHabitResolvedOnDate(context, habitId, todayIso)

        val nextDayTrigger = HabitReminderScheduleMath.nextScheduledBaseTrigger(
            record = resolvedRecord,
            afterDate = today,
        )
        HabitReminderAlarmScheduler.scheduleSingleAlarm(
            context = context,
            habitId = resolvedRecord.id,
            triggerAtEpochMs = nextDayTrigger.triggerAtEpochMs,
            triggerKind = nextDayTrigger.triggerKind,
        )

        cancelOrRescheduleEndOfDayIfResolved(
            context = context,
            today = today,
            nowEpochMs = nowEpochMs,
        )

        HabitReminderStore.enqueuePendingAction(
            context = context,
            habitId = habitId,
            actionId = actionId,
            dateIso = todayIso,
            recordedAtEpochMs = nowEpochMs,
        )
        MainActivity.notifyPendingNativeActionsIfAttached()
    }

    private fun cancelOrRescheduleEndOfDayIfResolved(
        context: Context,
        today: LocalDate,
        nowEpochMs: Long,
    ) {
        val eodHabits = HabitReminderStore.getEodHabits(context)
        if (HabitReminderScheduleMath.hasUnresolvedHabitOnDate(eodHabits, today)) {
            return
        }
        HabitReminderNotifier.cancelEndOfDayNotification(context)
        val eodConfig = HabitReminderStore.getEndOfDayReminder(context) ?: return
        val nextEodTriggerEpochMs =
            HabitReminderScheduleMath.computeNextEndOfDayTriggerEpochMs(
                hour = eodConfig.hour,
                minute = eodConfig.minute,
                nowEpochMs = nowEpochMs,
                eodHabits = eodHabits,
            )
        if (nextEodTriggerEpochMs != null) {
            HabitReminderAlarmScheduler.scheduleEndOfDayAlarm(
                context = context,
                triggerAtEpochMs = nextEodTriggerEpochMs,
            )
        } else {
            HabitReminderAlarmScheduler.cancelEndOfDayAlarm(context)
        }
    }
}
