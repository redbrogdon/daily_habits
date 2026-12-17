package dev.redbrogdon.dailyhabits

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Main FlutterActivity registering the native Android reminder MethodChannel,
 * validating notification body tap intents (`extra_habit_id`), and relaying
 * live background notification action signals when attached.
 */
class MainActivity : FlutterActivity() {
    private var reminderChannel: MethodChannel? = null
    private var channelInitialized: Boolean = false
    private var pendingLaunchHabitId: String? = null
    private var pendingLaunchEndOfDay: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureNotificationTapIntent(intent, deliverImmediately = false)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HabitReminderIds.METHOD_CHANNEL_NAME,
        )
        channel.setMethodCallHandler(
            HabitReminderChannelHandler(
                context = applicationContext,
                consumeInitialTapHabitId = {
                    val pending = pendingLaunchHabitId
                    pendingLaunchHabitId = null
                    pending
                },
                consumeInitialTapEndOfDay = {
                    val pending = pendingLaunchEndOfDay
                    pendingLaunchEndOfDay = false
                    pending
                },
                onChannelInitialized = {
                    channelInitialized = true
                    activeChannel = channel
                },
            ),
        )
        reminderChannel = channel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureNotificationTapIntent(intent, deliverImmediately = true)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (activeChannel === reminderChannel) {
            activeChannel = null
        }
        reminderChannel?.setMethodCallHandler(null)
        reminderChannel = null
        channelInitialized = false
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun captureNotificationTapIntent(intent: Intent?, deliverImmediately: Boolean) {
        if (intent == null) {
            return
        }
        val isEndOfDayTap = try {
            intent.getBooleanExtra(HabitReminderIds.EXTRA_END_OF_DAY_REMINDER, false)
        } catch (_: Exception) {
            false
        }
        if (isEndOfDayTap) {
            // Clear extra so configuration changes do not replay the tap.
            try {
                intent.removeExtra(HabitReminderIds.EXTRA_END_OF_DAY_REMINDER)
            } catch (_: Exception) {
                return
            }
            val channel = reminderChannel
            if (deliverImmediately && channelInitialized && channel != null) {
                mainHandler.post {
                    try {
                        channel.invokeMethod(
                            "onEndOfDayReminderTap",
                            emptyMap<String, Any>(),
                        )
                    } catch (_: Exception) {
                        // Ignore if Dart engine detached concurrently.
                    }
                }
            } else {
                pendingLaunchEndOfDay = true
                pendingLaunchHabitId = null
            }
            return
        }

        val rawHabitId = try {
            intent.getStringExtra(HabitReminderIds.EXTRA_HABIT_ID)
        } catch (_: Exception) {
            return
        }
        if (!HabitReminderIds.isValidHabitId(rawHabitId) || rawHabitId == null) {
            return
        }
        // Clear extra so configuration changes do not replay the tap.
        try {
            intent.removeExtra(HabitReminderIds.EXTRA_HABIT_ID)
        } catch (_: Exception) {
            return
        }
        val channel = reminderChannel
        if (deliverImmediately && channelInitialized && channel != null) {
            mainHandler.post {
                try {
                    channel.invokeMethod(
                        "onNotificationTap",
                        mapOf("habitId" to rawHabitId),
                    )
                } catch (_: Exception) {
                    // Ignore if Dart engine detached concurrently.
                }
            }
        } else {
            pendingLaunchHabitId = rawHabitId
            pendingLaunchEndOfDay = false
        }
    }

    companion object {
        private val mainHandler = Handler(Looper.getMainLooper())

        @Volatile
        private var activeChannel: MethodChannel? = null

        /**
         * Signals the live Dart engine on the main thread that one or more
         * durable native notification actions were enqueued in
         * [HabitReminderStore].
         */
        fun notifyPendingNativeActionsIfAttached() {
            val channel = activeChannel ?: return
            mainHandler.post {
                try {
                    channel.invokeMethod("onPendingNativeActions", emptyMap<String, Any>())
                } catch (_: Exception) {
                    // Ignore if Dart engine detached concurrently.
                }
            }
        }
    }
}
