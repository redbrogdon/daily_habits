package dev.redbrogdon.dailyhabits

/**
 * Deterministic FNV-1a 32-bit notification/alarm ID helpers, intent constants,
 * and strict input validation shared across the native Android reminder engine.
 */
object HabitReminderIds {
    /** MethodChannel name bridging Dart and native Android reminder storage/alarms. */
    const val METHOD_CHANNEL_NAME = "dev.redbrogdon.dailyhabits/reminders"

    /** Explicit broadcast action for firing a scheduled reminder/nudge/post-snooze alarm. */
    const val ACTION_FIRE_REMINDER = "dev.redbrogdon.dailyhabits.action.FIRE_REMINDER"

    /** Explicit broadcast action for handling notification action buttons. */
    const val ACTION_NOTIFICATION_ACTION = "dev.redbrogdon.dailyhabits.action.NOTIFICATION_ACTION"

    /** Intent extra carrying the validated target habit ID. */
    const val EXTRA_HABIT_ID = "extra_habit_id"

    /** Intent extra carrying the semantic trigger kind (`initial`, `nudge`, `post_snooze`). */
    const val EXTRA_TRIGGER_KIND = "extra_trigger_kind"

    /** Intent extra carrying the notification action identifier. */
    const val EXTRA_ACTION_ID = "extra_action_id"

    /** Wire action ID for `"Done"`. */
    const val ACTION_ID_MARK_DONE = "mark_done"

    /** Wire action ID for `"Skipped"`. */
    const val ACTION_ID_SKIP_TODAY = "skip_today"

    /** Wire action ID for `"Snooze"`. */
    const val ACTION_ID_SNOOZE = "snooze_30m"

    /** Wire trigger kind for the day's initial reminder. */
    const val TRIGGER_KIND_INITIAL = "initial"

    /** Wire trigger kind for a 5-minute follow-up nudge. */
    const val TRIGGER_KIND_NUDGE = "nudge"

    /** Wire trigger kind for a 30-minute post-snooze reminder. */
    const val TRIGGER_KIND_POST_SNOOZE = "post_snooze"

    /**
     * Reserved OS notification ID for the single daily end-of-day reminder.
     * Strictly `< 8` so it is disjoint from every habit `baseId(habitId)` (`>= 8`).
     */
    const val END_OF_DAY_NOTIFICATION_ID = 1

    /** Reserved `AlarmManager` PendingIntent request code for the end-of-day reminder (`< 8`). */
    const val END_OF_DAY_ALARM_REQUEST_CODE = 1

    /** Reserved content tap PendingIntent request code for the end-of-day reminder (`< 8`). */
    const val END_OF_DAY_CONTENT_TAP_REQUEST_CODE = 2

    /** Explicit broadcast action for firing the single daily end-of-day reminder alarm. */
    const val ACTION_FIRE_END_OF_DAY_REMINDER =
        "dev.redbrogdon.dailyhabits.action.FIRE_END_OF_DAY_REMINDER"

    /** Intent extra marking a launch/tap from the daily end-of-day reminder notification. */
    const val EXTRA_END_OF_DAY_REMINDER = "extra_end_of_day_reminder"

    /** Notification title rendered for the daily end-of-day reminder. */
    const val END_OF_DAY_NOTIFICATION_TITLE = "Wrap up your day"

    /** Notification body rendered for the daily end-of-day reminder. */
    const val END_OF_DAY_NOTIFICATION_BODY =
        "Make sure you finish recording your habits for the day."

    private val HABIT_ID_REGEX = Regex("^[a-zA-Z0-9_-]{1,64}$")

    /**
     * Validates a habit ID against the locked contract regex (`^[a-zA-Z0-9_-]{1,64}$`,
     * excluding reserved route segment `"new"`).
     */
    fun isValidHabitId(raw: String?): Boolean {
        if (raw == null || raw == "new") {
            return false
        }
        return HABIT_ID_REGEX.matches(raw)
    }

    /**
     * Computes the deterministic FNV-1a 32-bit base ID shifted left by 3 bits,
     * matching Dart's `notificationIdForHabitSlot(habitId, 0)` 1-to-1.
     */
    fun baseId(habitId: String): Int {
        var hash = 0x811c9dc5L
        for (byte in habitId.toByteArray(Charsets.UTF_8)) {
            hash = hash xor (byte.toLong() and 0xFFL)
            hash = (hash * 0x01000193L) and 0xFFFFFFFFL
        }
        var base = ((hash and 0x0FFFFFFFL) shl 3).toInt()
        if (base == 0) {
            base = 8
        }
        return base
    }

    /** Single notification ID and single `AlarmManager` PendingIntent request code (`baseId | 0`). */
    fun alarmAndNotificationId(habitId: String): Int = baseId(habitId)

    /** Notification content body tap PendingIntent request code (`baseId | 1`). */
    fun contentTapRequestCode(habitId: String): Int = baseId(habitId) or 1

    /** `"Done"` action PendingIntent request code (`baseId | 2`). */
    fun doneActionRequestCode(habitId: String): Int = baseId(habitId) or 2

    /** `"Skipped"` action PendingIntent request code (`baseId | 3`). */
    fun skippedActionRequestCode(habitId: String): Int = baseId(habitId) or 3

    /** `"Snooze"` action PendingIntent request code (`baseId | 4`). */
    fun snoozeActionRequestCode(habitId: String): Int = baseId(habitId) or 4
}
