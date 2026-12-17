package dev.redbrogdon.dailyhabits

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Strict `MethodChannel` dispatcher bridging Dart `AndroidReminderBridge` calls
 * into the native Android self-chaining reminder engine.
 */
class HabitReminderChannelHandler(
    private val context: Context,
    private val consumeInitialTapHabitId: () -> String?,
    private val consumeInitialTapEndOfDay: () -> Boolean,
    private val onChannelInitialized: () -> Unit,
) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "initialize" -> handleInitialize(result)
                "getExactAlarmPermissionStatus" -> {
                    result.success(HabitReminderAlarmScheduler.canScheduleExactAlarms(context))
                }
                "requestExactAlarmPermission" -> handleRequestExactAlarmPermission(result)
                "syncHabit" -> handleSyncHabit(call, result)
                "cancelHabit" -> handleCancelHabit(call, result)
                "syncEndOfDayReminder" -> handleSyncEndOfDayReminder(call, result)
                "reconcileAll" -> handleReconcileAll(call, result)
                "getPendingActions" -> handleGetPendingActions(result)
                "acknowledgePendingActions" -> handleAcknowledgePendingActions(call, result)
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("INTERNAL_ERROR", "Reminder operation failed.", null)
        }
    }

    private fun handleInitialize(result: MethodChannel.Result) {
        HabitReminderNotifier.ensureChannel(context)
        onChannelInitialized()
        val initialTap = consumeInitialTapHabitId()
        val initialTapEndOfDay = consumeInitialTapEndOfDay()
        val exactGranted = HabitReminderAlarmScheduler.canScheduleExactAlarms(context)
        result.success(
            mapOf(
                "initialTapHabitId" to initialTap,
                "initialTapEndOfDay" to initialTapEndOfDay,
                "exactAlarmGranted" to exactGranted,
            ),
        )
    }

    private fun handleRequestExactAlarmPermission(result: MethodChannel.Result) {
        val alreadyGranted = HabitReminderAlarmScheduler.canScheduleExactAlarms(context)
        if (!alreadyGranted && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val settingsIntent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                    data = Uri.parse("package:${context.packageName}")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(settingsIntent)
            } catch (_: Exception) {
                // Device OEM missing exact-alarm settings screen; fall back gracefully.
            }
        }
        result.success(HabitReminderAlarmScheduler.canScheduleExactAlarms(context))
    }

    private fun handleSyncHabit(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error("INVALID_ARGS", "Missing syncHabit arguments.", null)
            return
        }
        val habitMap = args["habit"] as? Map<*, *>
        val incoming = if (habitMap != null) {
            HabitReminderStore.parseDartHabitPayload(habitMap)
        } else {
            null
        }
        if (incoming == null) {
            result.error("INVALID_ARGS", "Invalid habit reminder payload.", null)
            return
        }

        val notificationsAllowed = args["notificationsAllowed"] == true
        val rearmIfPastToday = args["rearmIfPastToday"] == true
        val nowEpochMs = (args["nowEpochMs"] as? Number)?.toLong()
            ?.takeIf { it > 0L }
            ?: System.currentTimeMillis()

        val merged = HabitReminderStore.upsertFromDart(
            context = context,
            incoming = incoming,
            nowEpochMs = nowEpochMs,
            rearmIfPastToday = rearmIfPastToday,
        )

        val today = HabitReminderScheduleMath.localDateOf(nowEpochMs)
        val todayIso = today.toString()

        val scheduledCount = if (notificationsAllowed) {
            HabitReminderNotifier.ensureChannel(context)
            val nextTrigger = HabitReminderScheduleMath.computeNextAlarmTrigger(
                record = merged,
                nowEpochMs = nowEpochMs,
                rearmIfPastToday = rearmIfPastToday,
            )
            if (merged.resolvedDateIso == todayIso ||
                !HabitReminderScheduleMath.isScheduledOn(merged.weekdays, today) ||
                nextTrigger.triggerKind == HabitReminderIds.TRIGGER_KIND_INITIAL
            ) {
                HabitReminderNotifier.cancelNotification(context, merged.id)
            }
            HabitReminderAlarmScheduler.scheduleSingleAlarm(
                context = context,
                habitId = merged.id,
                triggerAtEpochMs = nextTrigger.triggerAtEpochMs,
                triggerKind = nextTrigger.triggerKind,
            )
            1
        } else {
            HabitReminderAlarmScheduler.cancelAlarm(context, merged.id)
            HabitReminderNotifier.cancelNotification(context, merged.id)
            0
        }

        result.success(
            mapOf(
                "scheduledCount" to scheduledCount,
                "exactAlarmGranted" to HabitReminderAlarmScheduler.canScheduleExactAlarms(context),
            ),
        )
    }

    private fun handleCancelHabit(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val habitId = args?.get("habitId") as? String
        if (!HabitReminderIds.isValidHabitId(habitId) || habitId == null) {
            result.error("INVALID_ARGS", "Invalid habitId.", null)
            return
        }
        HabitReminderAlarmScheduler.cancelAlarm(context, habitId)
        HabitReminderNotifier.cancelNotification(context, habitId)
        HabitReminderStore.removeHabit(context, habitId)
        result.success(null)
    }

    private fun parseEodHabits(rawList: List<*>?): List<EndOfDayHabitState> {
        if (rawList == null) {
            return emptyList()
        }
        val parsed = mutableListOf<EndOfDayHabitState>()
        for (item in rawList) {
            val map = item as? Map<*, *> ?: continue
            val state = HabitReminderStore.parseDartEodHabitPayload(map) ?: continue
            parsed.add(state)
        }
        return parsed
    }

    private fun handleSyncEndOfDayReminder(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error("INVALID_ARGS", "Missing syncEndOfDayReminder arguments.", null)
            return
        }
        val rawReminder = args["endOfDayReminder"]
        val config = if (rawReminder == null) {
            null
        } else {
            val map = rawReminder as? Map<*, *>
            val parsed = HabitReminderStore.parseEndOfDayPayload(map)
            if (parsed == null) {
                result.error("INVALID_ARGS", "Invalid end-of-day reminder payload.", null)
                return
            }
            parsed
        }

        val parsedEodHabits = parseEodHabits(args["eodHabits"] as? List<*>)
        HabitReminderStore.setEodHabits(context, parsedEodHabits)
        val eodHabits = HabitReminderStore.getEodHabits(context)

        val notificationsAllowed = args["notificationsAllowed"] == true
        val nowEpochMs = (args["nowEpochMs"] as? Number)?.toLong()
            ?.takeIf { it > 0L }
            ?: System.currentTimeMillis()
        val today = HabitReminderScheduleMath.localDateOf(nowEpochMs)
        val hasUnresolvedToday = HabitReminderScheduleMath.hasUnresolvedHabitOnDate(
            eodHabits = eodHabits,
            date = today,
        )

        HabitReminderStore.setEndOfDayReminder(context, config)
        if (!notificationsAllowed || config == null || !hasUnresolvedToday) {
            HabitReminderNotifier.cancelEndOfDayNotification(context)
        }

        val nextTriggerEpochMs = if (notificationsAllowed && config != null) {
            HabitReminderScheduleMath.computeNextEndOfDayTriggerEpochMs(
                hour = config.hour,
                minute = config.minute,
                nowEpochMs = nowEpochMs,
                eodHabits = eodHabits,
            )
        } else {
            null
        }

        val scheduledCount = if (nextTriggerEpochMs != null) {
            HabitReminderNotifier.ensureChannel(context)
            HabitReminderAlarmScheduler.scheduleEndOfDayAlarm(
                context = context,
                triggerAtEpochMs = nextTriggerEpochMs,
            )
            1
        } else {
            HabitReminderAlarmScheduler.cancelEndOfDayAlarm(context)
            0
        }

        result.success(
            mapOf(
                "scheduledCount" to scheduledCount,
                "exactAlarmGranted" to HabitReminderAlarmScheduler.canScheduleExactAlarms(context),
            ),
        )
    }

    private fun handleReconcileAll(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        if (args == null) {
            result.error("INVALID_ARGS", "Missing reconcileAll arguments.", null)
            return
        }
        val rawHabits = args["habits"] as? List<*>
        if (rawHabits == null) {
            result.error("INVALID_ARGS", "Missing habits list.", null)
            return
        }

        val rawEndOfDay = args["endOfDayReminder"]
        val endOfDayConfig = if (rawEndOfDay == null) {
            null
        } else {
            val map = rawEndOfDay as? Map<*, *>
            val parsed = HabitReminderStore.parseEndOfDayPayload(map)
            if (parsed == null) {
                result.error("INVALID_ARGS", "Invalid end-of-day reminder payload.", null)
                return
            }
            parsed
        }

        val parsedHabits = mutableListOf<HabitNativeRecord>()
        for (item in rawHabits) {
            val map = item as? Map<*, *> ?: continue
            val record = HabitReminderStore.parseDartHabitPayload(map) ?: continue
            parsedHabits.add(record)
        }

        val notificationsAllowed = args["notificationsAllowed"] == true
        val nowEpochMs = (args["nowEpochMs"] as? Number)?.toLong()
            ?.takeIf { it > 0L }
            ?: System.currentTimeMillis()
        val today = HabitReminderScheduleMath.localDateOf(nowEpochMs)
        val todayIso = today.toString()

        val (mergedHabits, prunedIds) = HabitReminderStore.reconcileFromDart(
            context = context,
            incomingList = parsedHabits,
            nowEpochMs = nowEpochMs,
        )

        val parsedEodHabits = if (args.containsKey("eodHabits")) {
            parseEodHabits(args["eodHabits"] as? List<*>)
        } else {
            mergedHabits.map { record ->
                EndOfDayHabitState(
                    id = record.id,
                    weekdays = record.weekdays,
                    resolvedDateIso = record.resolvedDateIso,
                )
            }
        }
        HabitReminderStore.setEodHabits(context, parsedEodHabits)
        val eodHabits = HabitReminderStore.getEodHabits(context)

        for (prunedId in prunedIds) {
            HabitReminderAlarmScheduler.cancelAlarm(context, prunedId)
            HabitReminderNotifier.cancelNotification(context, prunedId)
        }

        var scheduledCount = 0
        if (notificationsAllowed) {
            HabitReminderNotifier.ensureChannel(context)
            for (record in mergedHabits) {
                val nextTrigger = HabitReminderScheduleMath.computeNextAlarmTrigger(
                    record = record,
                    nowEpochMs = nowEpochMs,
                    rearmIfPastToday = false,
                )
                if (record.resolvedDateIso == todayIso ||
                    !HabitReminderScheduleMath.isScheduledOn(record.weekdays, today) ||
                    nextTrigger.triggerKind == HabitReminderIds.TRIGGER_KIND_INITIAL
                ) {
                    HabitReminderNotifier.cancelNotification(context, record.id)
                }
                HabitReminderAlarmScheduler.scheduleSingleAlarm(
                    context = context,
                    habitId = record.id,
                    triggerAtEpochMs = nextTrigger.triggerAtEpochMs,
                    triggerKind = nextTrigger.triggerKind,
                )
                scheduledCount += 1
            }
        } else {
            for (record in mergedHabits) {
                HabitReminderAlarmScheduler.cancelAlarm(context, record.id)
                HabitReminderNotifier.cancelNotification(context, record.id)
            }
        }

        HabitReminderStore.setEndOfDayReminder(context, endOfDayConfig)
        val hasUnresolvedToday = HabitReminderScheduleMath.hasUnresolvedHabitOnDate(
            eodHabits = eodHabits,
            date = today,
        )
        if (!notificationsAllowed || endOfDayConfig == null || !hasUnresolvedToday) {
            HabitReminderNotifier.cancelEndOfDayNotification(context)
        }

        val nextEodTriggerEpochMs = if (notificationsAllowed && endOfDayConfig != null) {
            HabitReminderScheduleMath.computeNextEndOfDayTriggerEpochMs(
                hour = endOfDayConfig.hour,
                minute = endOfDayConfig.minute,
                nowEpochMs = nowEpochMs,
                eodHabits = eodHabits,
            )
        } else {
            null
        }
        if (nextEodTriggerEpochMs != null) {
            HabitReminderNotifier.ensureChannel(context)
            HabitReminderAlarmScheduler.scheduleEndOfDayAlarm(
                context = context,
                triggerAtEpochMs = nextEodTriggerEpochMs,
            )
            scheduledCount += 1
        } else {
            HabitReminderAlarmScheduler.cancelEndOfDayAlarm(context)
        }

        result.success(
            mapOf(
                "scheduledCount" to scheduledCount,
                "exactAlarmGranted" to HabitReminderAlarmScheduler.canScheduleExactAlarms(context),
            ),
        )
    }

    private fun handleGetPendingActions(result: MethodChannel.Result) {
        val actions = HabitReminderStore.getPendingActions(context).map { record ->
            mapOf(
                "id" to record.id,
                "habitId" to record.habitId,
                "action" to record.action,
                "dateIso" to record.dateIso,
                "recordedAtEpochMs" to record.recordedAtEpochMs,
            )
        }
        result.success(actions)
    }

    private fun handleAcknowledgePendingActions(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val args = call.arguments as? Map<*, *>
        val rawIds = args?.get("actionIds") as? List<*>
        if (rawIds == null) {
            result.error("INVALID_ARGS", "Missing actionIds list.", null)
            return
        }
        val validIds = rawIds.mapNotNull { item ->
            val id = item as? String
            if (id != null && id.isNotEmpty() && id.length <= 64) id else null
        }
        HabitReminderStore.acknowledgePendingActions(context, validIds)
        result.success(null)
    }
}
