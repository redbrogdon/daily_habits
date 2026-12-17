package dev.redbrogdon.dailyhabits

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.time.ZoneId
import java.util.concurrent.atomic.AtomicLong

/**
 * Ephemeral native reminder rule and runtime state persisted in
 * `daily_habits_native_reminders` (`MODE_PRIVATE`).
 */
data class HabitNativeRecord(
    val id: String,
    val title: String,
    val note: String,
    val hour: Int,
    val minute: Int,
    val weekdays: List<Int>,
    val resolvedDateIso: String? = null,
    val baseTriggeredDateIso: String? = null,
    val snoozedDateIso: String? = null,
    val snoozedUntilEpochMs: Long? = null,
)

/**
 * Durable notification action awaiting two-phase Dart replay into
 * `LocalHabitRepository`.
 */
data class PendingActionRecord(
    val id: String,
    val habitId: String,
    val action: String,
    val dateIso: String,
    val recordedAtEpochMs: Long,
)

/**
 * Optional single daily end-of-day reminder wall-clock configuration persisted in
 * `daily_habits_native_reminders`.
 */
data class EndOfDayReminderConfig(
    val hour: Int,
    val minute: Int,
)

/**
 * Minimal active-habit schedule and today-resolution state persisted in
 * `daily_habits_native_reminders` for conditional end-of-day evaluation.
 */
data class EndOfDayHabitState(
    val id: String,
    val weekdays: List<Int>,
    val resolvedDateIso: String? = null,
)

/**
 * `@Synchronized` ephemeral native reminder store backed by `MODE_PRIVATE`
 * `SharedPreferences` (`daily_habits_native_reminders`).
 *
 * Enforces a `512 KiB` pre-parse byte cap, strict JSON validation, self-healing
 * on corrupt payloads (never touching Flutter's `HabitRepository` keys), max
 * `200` habits, and max `400` pending actions with supersede-by-`(habitId, dateIso)`
 * deduplication.
 */
object HabitReminderStore {
    /** SharedPreferences key persisting active habits for conditional EoD evaluation. */
    const val KEY_EOD_HABITS_JSON = "eod_habits_json"

    private const val PREFS_NAME = "daily_habits_native_reminders"
    private const val KEY_HABITS_JSON = "habits_json"
    private const val KEY_PENDING_ACTIONS_JSON = "pending_actions_json"
    private const val KEY_END_OF_DAY_JSON = "end_of_day_json"
    private const val SCHEMA_VERSION = 1
    private const val MAX_BYTES = 512 * 1024
    private const val MAX_HABITS = 200
    private const val MAX_PENDING_ACTIONS = 400
    private const val MAX_TITLE_LENGTH = 80
    private const val MAX_NOTE_LENGTH = 240
    private const val MAX_ACTION_ID_LENGTH = 64

    private val actionSequence = AtomicLong(0L)

    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    /** Returns all validated active reminder habits persisted natively. */
    @Synchronized
    fun getAllHabits(context: Context): List<HabitNativeRecord> {
        return readHabitsLocked(prefs(context))
    }

    /** Returns the persisted native reminder record for [habitId], or `null` if absent or invalid. */
    @Synchronized
    fun getHabit(context: Context, habitId: String): HabitNativeRecord? {
        if (!HabitReminderIds.isValidHabitId(habitId)) {
            return null
        }
        return readHabitsLocked(prefs(context)).firstOrNull { it.id == habitId }
    }

    /** Replaces or inserts [updated] in native reminder storage (capped at `200` habits). */
    @Synchronized
    fun updateHabitRecord(context: Context, updated: HabitNativeRecord) {
        val sp = prefs(context)
        val current = readHabitsLocked(sp).toMutableList()
        val index = current.indexOfFirst { it.id == updated.id }
        if (index >= 0) {
            current[index] = updated
        } else if (current.size < MAX_HABITS) {
            current.add(updated)
        }
        writeHabitsLocked(sp, current)
    }

    /**
     * Merges an incoming Dart habit payload with existing native runtime state
     * following Contract §6.4.5 preservation rules.
     */
    @Synchronized
    fun upsertFromDart(
        context: Context,
        incoming: HabitNativeRecord,
        nowEpochMs: Long,
        rearmIfPastToday: Boolean,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): HabitNativeRecord {
        val sp = prefs(context)
        val current = readHabitsLocked(sp).toMutableList()
        val existingIndex = current.indexOfFirst { it.id == incoming.id }
        val existing = if (existingIndex >= 0) current[existingIndex] else null
        val merged = mergeRecordState(
            existing = existing,
            incoming = incoming,
            nowEpochMs = nowEpochMs,
            rearmIfPastToday = rearmIfPastToday,
            zoneId = zoneId,
        )
        if (existingIndex >= 0) {
            current[existingIndex] = merged
        } else if (current.size < MAX_HABITS) {
            current.add(merged)
        }
        writeHabitsLocked(sp, current)
        return merged
    }

    /**
     * Replaces stored habits with [incomingList] (preserving runtime state for
     * unchanged schedules) and returns the merged list plus pruned habit IDs.
     */
    @Synchronized
    fun reconcileFromDart(
        context: Context,
        incomingList: List<HabitNativeRecord>,
        nowEpochMs: Long,
        zoneId: ZoneId = ZoneId.systemDefault(),
    ): Pair<List<HabitNativeRecord>, List<String>> {
        val sp = prefs(context)
        val existingList = readHabitsLocked(sp)
        val existingById = existingList.associateBy { it.id }

        val mergedList = mutableListOf<HabitNativeRecord>()
        val seenIds = mutableSetOf<String>()
        for (incoming in incomingList) {
            if (mergedList.size >= MAX_HABITS) {
                break
            }
            if (!seenIds.add(incoming.id)) {
                continue
            }
            val merged = mergeRecordState(
                existing = existingById[incoming.id],
                incoming = incoming,
                nowEpochMs = nowEpochMs,
                rearmIfPastToday = false,
                zoneId = zoneId,
            )
            mergedList.add(merged)
        }

        val prunedIds = existingList
            .map { it.id }
            .filter { !seenIds.contains(it) }

        writeHabitsLocked(sp, mergedList)
        return Pair(mergedList, prunedIds)
    }

    /** Removes the native reminder record for [habitId] if present. */
    @Synchronized
    fun removeHabit(context: Context, habitId: String) {
        val sp = prefs(context)
        val current = readHabitsLocked(sp)
        val filtered = current.filter { it.id != habitId }
        if (filtered.size != current.size) {
            writeHabitsLocked(sp, filtered)
        }
    }

    /**
     * Enqueues a durable `"Done"` or `"Skipped"` notification action for Dart
     * replay, deduplicating by `(habitId, dateIso)` and capping at `400` FIFO entries.
     */
    @Synchronized
    fun enqueuePendingAction(
        context: Context,
        habitId: String,
        actionId: String,
        dateIso: String,
        recordedAtEpochMs: Long,
    ): PendingActionRecord? {
        if (!HabitReminderIds.isValidHabitId(habitId)) {
            return null
        }
        if (actionId != HabitReminderIds.ACTION_ID_MARK_DONE &&
            actionId != HabitReminderIds.ACTION_ID_SKIP_TODAY
        ) {
            return null
        }
        if (!HabitReminderScheduleMath.isValidIsoDate(dateIso) || recordedAtEpochMs <= 0L) {
            return null
        }

        val sp = prefs(context)
        val queue = readPendingActionsLocked(sp).toMutableList()
        // Supersede-by-(habitId, dateIso) deduplication: latest tap wins.
        queue.removeAll { it.habitId == habitId && it.dateIso == dateIso }

        val seq = actionSequence.incrementAndGet()
        val record = PendingActionRecord(
            id = "${recordedAtEpochMs}_$seq",
            habitId = habitId,
            action = actionId,
            dateIso = dateIso,
            recordedAtEpochMs = recordedAtEpochMs,
        )
        queue.add(record)

        // Cap at MAX_PENDING_ACTIONS using FIFO drop-oldest.
        while (queue.size > MAX_PENDING_ACTIONS) {
            queue.removeAt(0)
        }

        writePendingActionsLocked(sp, queue)
        return record
    }

    /** Peeks all unacknowledged native notification actions awaiting Dart replay. */
    @Synchronized
    fun getPendingActions(context: Context): List<PendingActionRecord> {
        return readPendingActionsLocked(prefs(context))
    }

    /** Deletes acknowledged native notification actions whose IDs appear in [actionIds]. */
    @Synchronized
    fun acknowledgePendingActions(context: Context, actionIds: List<String>) {
        if (actionIds.isEmpty()) {
            return
        }
        val idSet = actionIds.toSet()
        val sp = prefs(context)
        val current = readPendingActionsLocked(sp)
        val remaining = current.filter { !idSet.contains(it.id) }
        if (remaining.size != current.size) {
            writePendingActionsLocked(sp, remaining)
        }
    }

    /**
     * Returns the persisted optional daily end-of-day reminder configuration,
     * or `null` if disabled or invalid.
     */
    @Synchronized
    fun getEndOfDayReminder(context: Context): EndOfDayReminderConfig? {
        return readEndOfDayLocked(prefs(context))
    }

    /**
     * Persists or clears (`null`) the single daily end-of-day reminder
     * configuration in `daily_habits_native_reminders`.
     */
    @Synchronized
    fun setEndOfDayReminder(context: Context, config: EndOfDayReminderConfig?) {
        val sp = prefs(context)
        if (config == null) {
            sp.edit().remove(KEY_END_OF_DAY_JSON).commit()
            return
        }
        if (config.hour !in 0..23 || config.minute !in 0..59) {
            return
        }
        val root = JSONObject().apply {
            put("schemaVersion", SCHEMA_VERSION)
            put("hour", config.hour)
            put("minute", config.minute)
        }
        val encoded = root.toString()
        if (encoded.toByteArray(Charsets.UTF_8).size <= MAX_BYTES) {
            sp.edit().putString(KEY_END_OF_DAY_JSON, encoded).commit()
        }
    }

    /**
     * Parses and validates an end-of-day reminder payload map received from Dart.
     */
    fun parseEndOfDayPayload(raw: Map<*, *>?): EndOfDayReminderConfig? {
        if (raw == null) {
            return null
        }
        val hour = (raw["hour"] as? Number)?.toInt() ?: return null
        val minute = (raw["minute"] as? Number)?.toInt() ?: return null
        if (hour !in 0..23 || minute !in 0..59) {
            return null
        }
        return EndOfDayReminderConfig(hour = hour, minute = minute)
    }

    /**
     * Returns all validated active habit states persisted natively for
     * conditional end-of-day evaluation.
     */
    @Synchronized
    fun getEodHabits(context: Context): List<EndOfDayHabitState> {
        return readEodHabitsLocked(prefs(context))
    }

    /**
     * Replaces the persisted active-habit list for conditional end-of-day
     * evaluation, enforcing strict validation, deduplication, and `200`-habit
     * and `512 KiB` caps.
     */
    @Synchronized
    fun setEodHabits(context: Context, habits: List<EndOfDayHabitState>) {
        val sp = prefs(context)
        val sanitized = mutableListOf<EndOfDayHabitState>()
        val seenIds = mutableSetOf<String>()
        for (item in habits) {
            if (sanitized.size >= MAX_HABITS) {
                break
            }
            if (!HabitReminderIds.isValidHabitId(item.id)) {
                continue
            }
            if (!seenIds.add(item.id)) {
                continue
            }
            if (item.weekdays.any { it !in 1..7 }) {
                continue
            }
            val sortedWeekdays = item.weekdays.distinct().sorted()
            if (sortedWeekdays.size != item.weekdays.size) {
                continue
            }
            val resolvedDateIso =
                if (item.resolvedDateIso != null &&
                    HabitReminderScheduleMath.isValidIsoDate(item.resolvedDateIso)
                ) {
                    item.resolvedDateIso
                } else {
                    null
                }
            sanitized.add(
                EndOfDayHabitState(
                    id = item.id,
                    weekdays = sortedWeekdays,
                    resolvedDateIso = resolvedDateIso,
                ),
            )
        }
        writeEodHabitsLocked(sp, sanitized)
    }

    /**
     * Marks [habitId] as resolved on [dateIso] inside the persisted EoD habit
     * list when present and valid.
     */
    @Synchronized
    fun markEodHabitResolvedOnDate(context: Context, habitId: String, dateIso: String) {
        if (!HabitReminderIds.isValidHabitId(habitId) ||
            !HabitReminderScheduleMath.isValidIsoDate(dateIso)
        ) {
            return
        }
        val sp = prefs(context)
        val current = readEodHabitsLocked(sp).toMutableList()
        val index = current.indexOfFirst { it.id == habitId }
        if (index < 0 || current[index].resolvedDateIso == dateIso) {
            return
        }
        current[index] = current[index].copy(resolvedDateIso = dateIso)
        writeEodHabitsLocked(sp, current)
    }

    /**
     * Parses and validates a single EoD habit state payload map received from Dart.
     */
    fun parseDartEodHabitPayload(raw: Map<*, *>): EndOfDayHabitState? {
        val id = raw["id"] as? String ?: return null
        if (!HabitReminderIds.isValidHabitId(id)) {
            return null
        }
        val rawWeekdays = raw["weekdays"] as? List<*> ?: return null
        val weekdays = mutableListOf<Int>()
        for (item in rawWeekdays) {
            val day = (item as? Number)?.toInt() ?: return null
            if (day !in 1..7) {
                return null
            }
            weekdays.add(day)
        }
        val sortedWeekdays = weekdays.distinct().sorted()
        if (sortedWeekdays.size != weekdays.size) {
            return null
        }

        val rawResolved = raw["resolvedDateIso"] as? String
        val resolvedDateIso =
            if (rawResolved != null && HabitReminderScheduleMath.isValidIsoDate(rawResolved)) {
                rawResolved
            } else {
                null
            }

        return EndOfDayHabitState(
            id = id,
            weekdays = sortedWeekdays,
            resolvedDateIso = resolvedDateIso,
        )
    }

    /**
     * Parses and validates a single habit payload map received from Dart.
     */
    fun parseDartHabitPayload(raw: Map<*, *>): HabitNativeRecord? {
        val id = raw["id"] as? String ?: return null
        if (!HabitReminderIds.isValidHabitId(id)) {
            return null
        }
        val rawTitle = raw["title"] as? String ?: return null
        if (rawTitle.contains('\n') || rawTitle.contains('\r')) {
            return null
        }
        val title = rawTitle.trim()
        if (title.isEmpty() || title.length > MAX_TITLE_LENGTH) {
            return null
        }

        val rawNote = (raw["note"] as? String) ?: ""
        val note = rawNote.trim().take(MAX_NOTE_LENGTH)

        val hour = (raw["hour"] as? Number)?.toInt() ?: return null
        val minute = (raw["minute"] as? Number)?.toInt() ?: return null
        if (hour !in 0..23 || minute !in 0..59) {
            return null
        }

        val rawWeekdays = raw["weekdays"] as? List<*> ?: return null
        val weekdays = mutableListOf<Int>()
        for (item in rawWeekdays) {
            val day = (item as? Number)?.toInt() ?: return null
            if (day !in 1..7) {
                return null
            }
            weekdays.add(day)
        }
        val sortedWeekdays = weekdays.distinct().sorted()
        if (sortedWeekdays.size != weekdays.size) {
            return null
        }

        val rawResolved = raw["resolvedDateIso"] as? String
        val resolvedDateIso =
            if (rawResolved != null && HabitReminderScheduleMath.isValidIsoDate(rawResolved)) {
                rawResolved
            } else {
                null
            }

        return HabitNativeRecord(
            id = id,
            title = title,
            note = note,
            hour = hour,
            minute = minute,
            weekdays = sortedWeekdays,
            resolvedDateIso = resolvedDateIso,
        )
    }

    private fun mergeRecordState(
        existing: HabitNativeRecord?,
        incoming: HabitNativeRecord,
        nowEpochMs: Long,
        rearmIfPastToday: Boolean,
        zoneId: ZoneId,
    ): HabitNativeRecord {
        val today = HabitReminderScheduleMath.localDateOf(nowEpochMs, zoneId)
        val todayIso = today.toString()

        val scheduleUnchanged = existing != null &&
            existing.hour == incoming.hour &&
            existing.minute == incoming.minute &&
            existing.weekdays == incoming.weekdays

        var baseTriggeredDateIso: String? = null
        var snoozedDateIso: String? = null
        var snoozedUntilEpochMs: Long? = null

        if (incoming.resolvedDateIso == todayIso) {
            // Resolved today -> cancel snooze cleanly while preserving baseTriggeredDateIso.
            baseTriggeredDateIso = if (scheduleUnchanged) existing?.baseTriggeredDateIso else null
            snoozedDateIso = null
            snoozedUntilEpochMs = null
        } else if (scheduleUnchanged && existing != null) {
            // Unchanged schedule/time and unresolved -> preserve active snooze and nudge loop.
            baseTriggeredDateIso = existing.baseTriggeredDateIso
            snoozedDateIso = existing.snoozedDateIso
            snoozedUntilEpochMs = existing.snoozedUntilEpochMs
        }

        if (rearmIfPastToday && incoming.resolvedDateIso != todayIso) {
            val isScheduledToday = HabitReminderScheduleMath.isScheduledOn(incoming.weekdays, today)
            val baseTodayEpochMs = HabitReminderScheduleMath.wallClockEpochMs(
                date = today,
                hour = incoming.hour,
                minute = incoming.minute,
                zoneId = zoneId,
            )
            if (isScheduledToday && nowEpochMs >= baseTodayEpochMs) {
                baseTriggeredDateIso = todayIso
            }
        }

        return incoming.copy(
            baseTriggeredDateIso = baseTriggeredDateIso,
            snoozedDateIso = snoozedDateIso,
            snoozedUntilEpochMs = snoozedUntilEpochMs,
        )
    }

    private fun readHabitsLocked(sp: SharedPreferences): List<HabitNativeRecord> {
        return try {
            val raw = sp.getString(KEY_HABITS_JSON, null) ?: return emptyList()
            if (raw.toByteArray(Charsets.UTF_8).size > MAX_BYTES) {
                sp.edit().remove(KEY_HABITS_JSON).commit()
                return emptyList()
            }
            val root = JSONObject(raw)
            if (root.optInt("schemaVersion", -1) != SCHEMA_VERSION) {
                sp.edit().remove(KEY_HABITS_JSON).commit()
                return emptyList()
            }
            val array = root.optJSONArray("habits") ?: run {
                sp.edit().remove(KEY_HABITS_JSON).commit()
                return emptyList()
            }
            val result = mutableListOf<HabitNativeRecord>()
            val seenIds = mutableSetOf<String>()
            for (i in 0 until array.length()) {
                if (result.size >= MAX_HABITS) {
                    break
                }
                val obj = array.optJSONObject(i) ?: continue
                val record = parseStoredHabit(obj) ?: continue
                if (seenIds.add(record.id)) {
                    result.add(record)
                }
            }
            result
        } catch (_: Exception) {
            sp.edit().remove(KEY_HABITS_JSON).commit()
            emptyList()
        }
    }

    private fun parseStoredHabit(obj: JSONObject): HabitNativeRecord? {
        val id = obj.optString("id", "")
        if (!HabitReminderIds.isValidHabitId(id)) {
            return null
        }
        val rawTitle = obj.optString("title", "")
        if (rawTitle.contains('\n') || rawTitle.contains('\r')) {
            return null
        }
        val title = rawTitle.trim()
        if (title.isEmpty() || title.length > MAX_TITLE_LENGTH) {
            return null
        }
        val note = obj.optString("note", "").trim().take(MAX_NOTE_LENGTH)

        if (!obj.has("hour") || !obj.has("minute")) {
            return null
        }
        val hour = obj.optInt("hour", -1)
        val minute = obj.optInt("minute", -1)
        if (hour !in 0..23 || minute !in 0..59) {
            return null
        }

        val weekdaysJson = obj.optJSONArray("weekdays") ?: return null
        val weekdays = mutableListOf<Int>()
        for (i in 0 until weekdaysJson.length()) {
            val day = weekdaysJson.optInt(i, -1)
            if (day !in 1..7) {
                return null
            }
            weekdays.add(day)
        }
        val distinctWeekdays = weekdays.distinct().sorted()
        if (distinctWeekdays.size != weekdays.size) {
            return null
        }

        val resolvedDateIso = optValidIsoDate(obj, "resolvedDateIso")
        val baseTriggeredDateIso = optValidIsoDate(obj, "baseTriggeredDateIso")
        val snoozedDateIso = optValidIsoDate(obj, "snoozedDateIso")
        val snoozedUntilEpochMs = if (!obj.isNull("snoozedUntilEpochMs") && obj.has("snoozedUntilEpochMs")) {
            val ms = obj.optLong("snoozedUntilEpochMs", -1L)
            if (ms > 0L) ms else null
        } else {
            null
        }

        return HabitNativeRecord(
            id = id,
            title = title,
            note = note,
            hour = hour,
            minute = minute,
            weekdays = distinctWeekdays,
            resolvedDateIso = resolvedDateIso,
            baseTriggeredDateIso = baseTriggeredDateIso,
            snoozedDateIso = snoozedDateIso,
            snoozedUntilEpochMs = snoozedUntilEpochMs,
        )
    }

    private fun optValidIsoDate(obj: JSONObject, key: String): String? {
        if (obj.isNull(key) || !obj.has(key)) {
            return null
        }
        val value = obj.optString(key, "")
        return if (HabitReminderScheduleMath.isValidIsoDate(value)) value else null
    }

    private fun writeHabitsLocked(sp: SharedPreferences, habits: List<HabitNativeRecord>) {
        val array = JSONArray()
        for (record in habits.take(MAX_HABITS)) {
            val weekdaysJson = JSONArray()
            for (day in record.weekdays) {
                weekdaysJson.put(day)
            }
            val item = JSONObject().apply {
                put("id", record.id)
                put("title", record.title)
                put("note", record.note)
                put("hour", record.hour)
                put("minute", record.minute)
                put("weekdays", weekdaysJson)
                put("resolvedDateIso", record.resolvedDateIso ?: JSONObject.NULL)
                put("baseTriggeredDateIso", record.baseTriggeredDateIso ?: JSONObject.NULL)
                put("snoozedDateIso", record.snoozedDateIso ?: JSONObject.NULL)
                put("snoozedUntilEpochMs", record.snoozedUntilEpochMs ?: JSONObject.NULL)
            }
            array.put(item)
        }
        val root = JSONObject().apply {
            put("schemaVersion", SCHEMA_VERSION)
            put("habits", array)
        }
        val encoded = root.toString()
        if (encoded.toByteArray(Charsets.UTF_8).size <= MAX_BYTES) {
            sp.edit().putString(KEY_HABITS_JSON, encoded).commit()
        }
    }

    private fun readPendingActionsLocked(sp: SharedPreferences): List<PendingActionRecord> {
        return try {
            val raw = sp.getString(KEY_PENDING_ACTIONS_JSON, null) ?: return emptyList()
            if (raw.toByteArray(Charsets.UTF_8).size > MAX_BYTES) {
                sp.edit().remove(KEY_PENDING_ACTIONS_JSON).commit()
                return emptyList()
            }
            val root = JSONObject(raw)
            if (root.optInt("schemaVersion", -1) != SCHEMA_VERSION) {
                sp.edit().remove(KEY_PENDING_ACTIONS_JSON).commit()
                return emptyList()
            }
            val array = root.optJSONArray("actions") ?: run {
                sp.edit().remove(KEY_PENDING_ACTIONS_JSON).commit()
                return emptyList()
            }
            val result = mutableListOf<PendingActionRecord>()
            for (i in 0 until array.length()) {
                if (result.size >= MAX_PENDING_ACTIONS) {
                    break
                }
                val obj = array.optJSONObject(i) ?: continue
                val id = obj.optString("id", "")
                val habitId = obj.optString("habitId", "")
                val action = obj.optString("action", "")
                val dateIso = obj.optString("dateIso", "")
                val recordedAt = obj.optLong("recordedAtEpochMs", -1L)
                if (id.isEmpty() || id.length > MAX_ACTION_ID_LENGTH) continue
                if (!HabitReminderIds.isValidHabitId(habitId)) continue
                if (action != HabitReminderIds.ACTION_ID_MARK_DONE &&
                    action != HabitReminderIds.ACTION_ID_SKIP_TODAY
                ) {
                    continue
                }
                if (!HabitReminderScheduleMath.isValidIsoDate(dateIso)) continue
                if (recordedAt <= 0L) continue
                result.add(
                    PendingActionRecord(
                        id = id,
                        habitId = habitId,
                        action = action,
                        dateIso = dateIso,
                        recordedAtEpochMs = recordedAt,
                    ),
                )
            }
            result
        } catch (_: Exception) {
            sp.edit().remove(KEY_PENDING_ACTIONS_JSON).commit()
            emptyList()
        }
    }

    private fun writePendingActionsLocked(
        sp: SharedPreferences,
        actions: List<PendingActionRecord>,
    ) {
        val array = JSONArray()
        for (action in actions.takeLast(MAX_PENDING_ACTIONS)) {
            val item = JSONObject().apply {
                put("id", action.id)
                put("habitId", action.habitId)
                put("action", action.action)
                put("dateIso", action.dateIso)
                put("recordedAtEpochMs", action.recordedAtEpochMs)
            }
            array.put(item)
        }
        val root = JSONObject().apply {
            put("schemaVersion", SCHEMA_VERSION)
            put("actions", array)
        }
        val encoded = root.toString()
        if (encoded.toByteArray(Charsets.UTF_8).size <= MAX_BYTES) {
            sp.edit().putString(KEY_PENDING_ACTIONS_JSON, encoded).commit()
        }
    }

    private fun readEndOfDayLocked(sp: SharedPreferences): EndOfDayReminderConfig? {
        return try {
            val raw = sp.getString(KEY_END_OF_DAY_JSON, null) ?: return null
            if (raw.toByteArray(Charsets.UTF_8).size > MAX_BYTES) {
                sp.edit().remove(KEY_END_OF_DAY_JSON).commit()
                return null
            }
            val root = JSONObject(raw)
            if (root.optInt("schemaVersion", -1) != SCHEMA_VERSION) {
                sp.edit().remove(KEY_END_OF_DAY_JSON).commit()
                return null
            }
            if (!root.has("hour") || !root.has("minute")) {
                sp.edit().remove(KEY_END_OF_DAY_JSON).commit()
                return null
            }
            val hour = root.optInt("hour", -1)
            val minute = root.optInt("minute", -1)
            if (hour !in 0..23 || minute !in 0..59) {
                sp.edit().remove(KEY_END_OF_DAY_JSON).commit()
                return null
            }
            EndOfDayReminderConfig(hour = hour, minute = minute)
        } catch (_: Exception) {
            sp.edit().remove(KEY_END_OF_DAY_JSON).commit()
            null
        }
    }

    private fun readEodHabitsLocked(sp: SharedPreferences): List<EndOfDayHabitState> {
        return try {
            val raw = sp.getString(KEY_EOD_HABITS_JSON, null) ?: return emptyList()
            if (raw.toByteArray(Charsets.UTF_8).size > MAX_BYTES) {
                sp.edit().remove(KEY_EOD_HABITS_JSON).commit()
                return emptyList()
            }
            val root = JSONObject(raw)
            if (root.optInt("schemaVersion", -1) != SCHEMA_VERSION) {
                sp.edit().remove(KEY_EOD_HABITS_JSON).commit()
                return emptyList()
            }
            val array = root.optJSONArray("habits") ?: run {
                sp.edit().remove(KEY_EOD_HABITS_JSON).commit()
                return emptyList()
            }
            val result = mutableListOf<EndOfDayHabitState>()
            val seenIds = mutableSetOf<String>()
            for (i in 0 until array.length()) {
                if (result.size >= MAX_HABITS) {
                    break
                }
                val obj = array.optJSONObject(i) ?: continue
                val record = parseStoredEodHabit(obj) ?: continue
                if (seenIds.add(record.id)) {
                    result.add(record)
                }
            }
            result
        } catch (_: Exception) {
            sp.edit().remove(KEY_EOD_HABITS_JSON).commit()
            emptyList()
        }
    }

    private fun parseStoredEodHabit(obj: JSONObject): EndOfDayHabitState? {
        val id = obj.optString("id", "")
        if (!HabitReminderIds.isValidHabitId(id)) {
            return null
        }
        val weekdaysJson = obj.optJSONArray("weekdays") ?: return null
        val weekdays = mutableListOf<Int>()
        for (i in 0 until weekdaysJson.length()) {
            val day = weekdaysJson.optInt(i, -1)
            if (day !in 1..7) {
                return null
            }
            weekdays.add(day)
        }
        val distinctWeekdays = weekdays.distinct().sorted()
        if (distinctWeekdays.size != weekdays.size) {
            return null
        }
        val resolvedDateIso = optValidIsoDate(obj, "resolvedDateIso")
        return EndOfDayHabitState(
            id = id,
            weekdays = distinctWeekdays,
            resolvedDateIso = resolvedDateIso,
        )
    }

    private fun writeEodHabitsLocked(
        sp: SharedPreferences,
        habits: List<EndOfDayHabitState>,
    ) {
        val array = JSONArray()
        for (record in habits.take(MAX_HABITS)) {
            val weekdaysJson = JSONArray()
            for (day in record.weekdays) {
                weekdaysJson.put(day)
            }
            val item = JSONObject().apply {
                put("id", record.id)
                put("weekdays", weekdaysJson)
                put("resolvedDateIso", record.resolvedDateIso ?: JSONObject.NULL)
            }
            array.put(item)
        }
        val root = JSONObject().apply {
            put("schemaVersion", SCHEMA_VERSION)
            put("habits", array)
        }
        val encoded = root.toString()
        if (encoded.toByteArray(Charsets.UTF_8).size <= MAX_BYTES) {
            sp.edit().putString(KEY_EOD_HABITS_JSON, encoded).commit()
        }
    }
}
