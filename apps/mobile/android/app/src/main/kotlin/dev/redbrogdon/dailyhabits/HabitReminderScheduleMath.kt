package dev.redbrogdon.dailyhabits

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * Planned single AlarmManager trigger timestamp and semantic trigger kind.
 */
data class PlannedTrigger(
    val triggerAtEpochMs: Long,
    val triggerKind: String,
)

/**
 * Deterministic outcome of evaluating an incoming alarm fire.
 */
data class AlarmFireDecision(
    val shouldNotify: Boolean,
    val notificationKind: String?,
    val nextBaseTriggeredDateIso: String?,
    val nextSnoozedDateIso: String?,
    val nextSnoozedUntilEpochMs: Long?,
    val nextTrigger: PlannedTrigger,
)

/**
 * Deterministic outcome of evaluating a `"Snooze"` (`+30 min`) notification action.
 */
data class SnoozeActionDecision(
    val nextBaseTriggeredDateIso: String?,
    val nextSnoozedDateIso: String?,
    val nextSnoozedUntilEpochMs: Long?,
    val nextTrigger: PlannedTrigger,
)

/**
 * Deterministic outcome of evaluating an incoming daily end-of-day alarm fire.
 */
data class EndOfDayFireDecision(
    val shouldNotify: Boolean,
    val nextTriggerEpochMs: Long?,
)

/**
 * Pure Kotlin scheduling math mirroring Dart's `ReminderScheduleEngine` 1-to-1:
 * - Every-5-minute nudging until resolved, snoozed, or local midnight (`23:59`).
 * - 30-minute Snooze with clean local-midnight rollover.
 * - `15s` early-fire jitter tolerance and stale-alarm midnight cutoff guard.
 * - DST-safe wall-clock and elapsed-epoch calculations via `java.time`.
 */
object HabitReminderScheduleMath {
    /** Follow-up nudge interval in minutes while unresolved. */
    const val NUDGE_INTERVAL_MINUTES: Long = 5L

    /** Pause duration in minutes when the user taps `"Snooze"`. */
    const val SNOOZE_DURATION_MINUTES: Long = 30L

    /** Early-fire RTC jitter tolerance window in milliseconds (`15s`). */
    const val TRIGGER_EARLY_TOLERANCE_MS: Long = 15L * 1000L
    private const val NUDGE_INTERVAL_MS: Long = NUDGE_INTERVAL_MINUTES * 60L * 1000L
    private const val SNOOZE_DURATION_MS: Long = SNOOZE_DURATION_MINUTES * 60L * 1000L
    private const val MIN_VALID_YEAR: Int = 2000

    private val ISO_DATE_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")

    /**
     * Strictly validates a `YYYY-MM-DD` Gregorian date string (`year >= 2000`).
     */
    fun isValidIsoDate(raw: String?): Boolean {
        if (raw == null || !ISO_DATE_REGEX.matches(raw)) {
            return false
        }
        return try {
            val parsed = LocalDate.parse(raw)
            parsed.year >= MIN_VALID_YEAR && parsed.toString() == raw
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Checks whether [weekdays] (`empty` = daily, otherwise ISO `1..7`) includes [date].
     */
    fun isScheduledOn(weekdays: List<Int>, date: LocalDate): Boolean {
        if (weekdays.isEmpty()) {
            return true
        }
        return weekdays.contains(date.dayOfWeek.value)
    }

    /**
     * Converts UTC [epochMs] into a [LocalDate] in [zoneId].
     */
    fun localDateOf(epochMs: Long, zoneId: ZoneId = ZoneId.systemDefault()): LocalDate {
        return Instant.ofEpochMilli(epochMs).atZone(zoneId).toLocalDate()
    }

    /**
     * Resolves a local calendar [date] and wall-clock ([hour], [minute]) into
     * UTC epoch milliseconds in [zoneId] (handles DST gaps and folds safely).
     */
    fun wallClockEpochMs(
        date: LocalDate,
        hour: Int,
        minute: Int,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): Long {
        return ZonedDateTime.of(date, LocalTime.of(hour, minute), zoneId)
            .toInstant()
            .toEpochMilli()
    }

    /**
     * Walks `1..7` days strictly after [fromDate] and returns the first date
     * scheduled by [weekdays].
     */
    fun nextScheduledDateAfter(weekdays: List<Int>, fromDate: LocalDate): LocalDate {
        for (delta in 1L..7L) {
            val candidate = fromDate.plusDays(delta)
            if (isScheduledOn(weekdays, candidate)) {
                return candidate
            }
        }
        return fromDate.plusDays(1L)
    }

    /**
     * Computes the base `initial` trigger for the next scheduled day strictly
     * after [afterDate].
     */
    fun nextScheduledBaseTrigger(
        record: HabitNativeRecord,
        afterDate: LocalDate,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): PlannedTrigger {
        val nextDate = nextScheduledDateAfter(record.weekdays, afterDate)
        return PlannedTrigger(
            triggerAtEpochMs = wallClockEpochMs(
                date = nextDate,
                hour = record.hour,
                minute = record.minute,
                zoneId = zoneId,
            ),
            triggerKind = HabitReminderIds.TRIGGER_KIND_INITIAL,
        )
    }

    /**
     * Computes the single next alarm trigger for [record] at [nowEpochMs]
     * (used on `syncHabit`, `reconcileAll`, boot, and time/timezone changes).
     */
    fun computeNextAlarmTrigger(
        record: HabitNativeRecord,
        nowEpochMs: Long,
        rearmIfPastToday: Boolean = false,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): PlannedTrigger {
        val today = localDateOf(nowEpochMs, zoneId)
        val todayIso = today.toString()

        if (!isScheduledOn(record.weekdays, today)) {
            return nextScheduledBaseTrigger(record, today, zoneId)
        }

        if (record.resolvedDateIso == todayIso) {
            return nextScheduledBaseTrigger(record, today, zoneId)
        }

        val snoozedUntil = record.snoozedUntilEpochMs
        if (record.snoozedDateIso == todayIso &&
            snoozedUntil != null &&
            snoozedUntil > nowEpochMs &&
            localDateOf(snoozedUntil, zoneId) == today
        ) {
            return PlannedTrigger(
                triggerAtEpochMs = snoozedUntil,
                triggerKind = HabitReminderIds.TRIGGER_KIND_POST_SNOOZE,
            )
        }

        val baseTodayEpochMs = wallClockEpochMs(
            date = today,
            hour = record.hour,
            minute = record.minute,
            zoneId = zoneId,
        )
        if (nowEpochMs < baseTodayEpochMs) {
            return PlannedTrigger(
                triggerAtEpochMs = baseTodayEpochMs,
                triggerKind = HabitReminderIds.TRIGGER_KIND_INITIAL,
            )
        }

        val shouldResumeNudging =
            record.baseTriggeredDateIso == todayIso ||
                rearmIfPastToday ||
                record.snoozedDateIso == todayIso

        if (shouldResumeNudging) {
            val nextNudgeEpochMs = nowEpochMs + NUDGE_INTERVAL_MS
            if (localDateOf(nextNudgeEpochMs, zoneId) == today) {
                return PlannedTrigger(
                    triggerAtEpochMs = nextNudgeEpochMs,
                    triggerKind = HabitReminderIds.TRIGGER_KIND_NUDGE,
                )
            }
        }

        return nextScheduledBaseTrigger(record, today, zoneId)
    }

    /**
     * Evaluates an incoming alarm fire inside `HabitReminderAlarmReceiver`.
     */
    fun evaluateAlarmFire(
        record: HabitNativeRecord,
        nowEpochMs: Long,
        scheduledKind: String,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): AlarmFireDecision {
        val today = localDateOf(nowEpochMs, zoneId)
        val todayIso = today.toString()

        // Check 1: Unscheduled today or already resolved today -> suppress silently.
        if (!isScheduledOn(record.weekdays, today) || record.resolvedDateIso == todayIso) {
            return AlarmFireDecision(
                shouldNotify = false,
                notificationKind = null,
                nextBaseTriggeredDateIso = record.baseTriggeredDateIso,
                nextSnoozedDateIso = null,
                nextSnoozedUntilEpochMs = null,
                nextTrigger = nextScheduledBaseTrigger(record, today, zoneId),
            )
        }

        // Check 2: Active future snooze today -> hold notification until expiry.
        val snoozedUntil = record.snoozedUntilEpochMs
        if (record.snoozedDateIso == todayIso &&
            snoozedUntil != null &&
            nowEpochMs + TRIGGER_EARLY_TOLERANCE_MS < snoozedUntil
        ) {
            if (localDateOf(snoozedUntil, zoneId) == today) {
                return AlarmFireDecision(
                    shouldNotify = false,
                    notificationKind = null,
                    nextBaseTriggeredDateIso = record.baseTriggeredDateIso,
                    nextSnoozedDateIso = record.snoozedDateIso,
                    nextSnoozedUntilEpochMs = snoozedUntil,
                    nextTrigger = PlannedTrigger(
                        triggerAtEpochMs = snoozedUntil,
                        triggerKind = HabitReminderIds.TRIGGER_KIND_POST_SNOOZE,
                    ),
                )
            }
            return AlarmFireDecision(
                shouldNotify = false,
                notificationKind = null,
                nextBaseTriggeredDateIso = record.baseTriggeredDateIso,
                nextSnoozedDateIso = null,
                nextSnoozedUntilEpochMs = null,
                nextTrigger = nextScheduledBaseTrigger(record, today, zoneId),
            )
        }

        // Check 3: Delayed yesterday alarm firing past midnight (or clock moved
        // backward before today's base time) -> never fire phantom alert.
        val baseTodayEpochMs = wallClockEpochMs(
            date = today,
            hour = record.hour,
            minute = record.minute,
            zoneId = zoneId,
        )
        if (nowEpochMs + TRIGGER_EARLY_TOLERANCE_MS < baseTodayEpochMs) {
            return AlarmFireDecision(
                shouldNotify = false,
                notificationKind = null,
                nextBaseTriggeredDateIso = record.baseTriggeredDateIso,
                nextSnoozedDateIso = null,
                nextSnoozedUntilEpochMs = null,
                nextTrigger = PlannedTrigger(
                    triggerAtEpochMs = baseTodayEpochMs,
                    triggerKind = HabitReminderIds.TRIGGER_KIND_INITIAL,
                ),
            )
        }

        // Check 4: Due now -> deliver heads-up alert & chain single next alarm.
        val notificationKind = when {
            record.snoozedDateIso == todayIso && snoozedUntil != null ->
                HabitReminderIds.TRIGGER_KIND_POST_SNOOZE
            record.baseTriggeredDateIso != todayIso &&
                scheduledKind == HabitReminderIds.TRIGGER_KIND_INITIAL ->
                HabitReminderIds.TRIGGER_KIND_INITIAL
            else -> HabitReminderIds.TRIGGER_KIND_NUDGE
        }

        val candidateEpochMs = nowEpochMs + NUDGE_INTERVAL_MS
        val nextTrigger = if (localDateOf(candidateEpochMs, zoneId) == today) {
            PlannedTrigger(
                triggerAtEpochMs = candidateEpochMs,
                triggerKind = HabitReminderIds.TRIGGER_KIND_NUDGE,
            )
        } else {
            nextScheduledBaseTrigger(record, today, zoneId)
        }

        return AlarmFireDecision(
            shouldNotify = true,
            notificationKind = notificationKind,
            nextBaseTriggeredDateIso = todayIso,
            nextSnoozedDateIso = null,
            nextSnoozedUntilEpochMs = null,
            nextTrigger = nextTrigger,
        )
    }

    /**
     * Evaluates tapping `"Snooze"` (`+30 min`) inside `HabitReminderActionReceiver`.
     */
    fun evaluateSnoozeAction(
        record: HabitNativeRecord,
        nowEpochMs: Long,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): SnoozeActionDecision {
        val today = localDateOf(nowEpochMs, zoneId)
        val todayIso = today.toString()
        val snoozeUntilEpochMs = nowEpochMs + SNOOZE_DURATION_MS

        if (localDateOf(snoozeUntilEpochMs, zoneId) == today &&
            isScheduledOn(record.weekdays, today) &&
            record.resolvedDateIso != todayIso
        ) {
            return SnoozeActionDecision(
                nextBaseTriggeredDateIso = todayIso,
                nextSnoozedDateIso = todayIso,
                nextSnoozedUntilEpochMs = snoozeUntilEpochMs,
                nextTrigger = PlannedTrigger(
                    triggerAtEpochMs = snoozeUntilEpochMs,
                    triggerKind = HabitReminderIds.TRIGGER_KIND_POST_SNOOZE,
                ),
            )
        }

        return SnoozeActionDecision(
            nextBaseTriggeredDateIso = null,
            nextSnoozedDateIso = null,
            nextSnoozedUntilEpochMs = null,
            nextTrigger = nextScheduledBaseTrigger(record, today, zoneId),
        )
    }

    /**
     * Returns `true` if any active habit in [eodHabits] is scheduled on [date]
     * and has not been resolved on that date.
     */
    fun hasUnresolvedHabitOnDate(
        eodHabits: List<EndOfDayHabitState>,
        date: LocalDate,
    ): Boolean {
        val dateIso = date.toString()
        return eodHabits.any { item ->
            isScheduledOn(item.weekdays, date) && item.resolvedDateIso != dateIso
        }
    }

    /**
     * Computes the next conditional end-of-day trigger timestamp in UTC epoch
     * milliseconds at ([hour], [minute]) relative to [nowEpochMs], or `null`
     * when [eodHabits] is empty.
     */
    fun computeNextEndOfDayTriggerEpochMs(
        hour: Int,
        minute: Int,
        nowEpochMs: Long,
        eodHabits: List<EndOfDayHabitState>,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): Long? {
        if (eodHabits.isEmpty()) {
            return null
        }
        val today = localDateOf(nowEpochMs, zoneId)
        val baseToday = wallClockEpochMs(
            date = today,
            hour = hour,
            minute = minute,
            zoneId = zoneId,
        )
        if (nowEpochMs < baseToday && hasUnresolvedHabitOnDate(eodHabits, today)) {
            return baseToday
        }
        for (offset in 1..7) {
            val candidateDate = today.plusDays(offset.toLong())
            if (eodHabits.any { isScheduledOn(it.weekdays, candidateDate) }) {
                return wallClockEpochMs(
                    date = candidateDate,
                    hour = hour,
                    minute = minute,
                    zoneId = zoneId,
                )
            }
        }
        return wallClockEpochMs(
            date = today.plusDays(1L),
            hour = hour,
            minute = minute,
            zoneId = zoneId,
        )
    }

    /**
     * Evaluates an incoming daily end-of-day alarm fire at [nowEpochMs].
     *
     * When firing earlier than [TRIGGER_EARLY_TOLERANCE_MS] before today's base
     * wall-clock time, suppresses delivery (`shouldNotify = false`) and re-arms
     * today's base timestamp when [hasUnresolvedToday] is `true` (or skips to
     * the next eligible scheduled day otherwise). At or after today's window,
     * notifies iff [hasUnresolvedToday] is `true` and chains the next eligible
     * scheduled day (`null` if [eodHabits] is empty).
     */
    fun evaluateEndOfDayAlarmFire(
        hour: Int,
        minute: Int,
        nowEpochMs: Long,
        hasUnresolvedToday: Boolean,
        eodHabits: List<EndOfDayHabitState> = emptyList(),
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): EndOfDayFireDecision {
        val today = localDateOf(nowEpochMs, zoneId)
        val baseTodayEpochMs = wallClockEpochMs(
            date = today,
            hour = hour,
            minute = minute,
            zoneId = zoneId,
        )
        if (nowEpochMs + TRIGGER_EARLY_TOLERANCE_MS < baseTodayEpochMs) {
            val nextEpochMs = if (hasUnresolvedToday) {
                baseTodayEpochMs
            } else {
                computeNextEndOfDayTriggerEpochMs(
                    hour = hour,
                    minute = minute,
                    nowEpochMs = baseTodayEpochMs + 1L,
                    eodHabits = eodHabits,
                    zoneId = zoneId,
                )
            }
            return EndOfDayFireDecision(
                shouldNotify = false,
                nextTriggerEpochMs = nextEpochMs,
            )
        }
        return EndOfDayFireDecision(
            shouldNotify = hasUnresolvedToday,
            nextTriggerEpochMs = computeNextEndOfDayTriggerEpochMs(
                hour = hour,
                minute = minute,
                nowEpochMs = baseTodayEpochMs + 1L,
                eodHabits = eodHabits,
                zoneId = zoneId,
            ),
        )
    }
}
