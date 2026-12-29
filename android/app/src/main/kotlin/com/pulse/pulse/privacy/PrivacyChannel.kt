package com.pulse.pulse.privacy

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * What Pulse may show outside itself, kept here for code that runs with no Flutter engine (the
 * capture notifier). The Dart side (lib/core/privacy/screen_privacy.dart) sends both values on
 * every start and whenever they change.
 */
object PrivacyPrefs {
    private const val PREFS = "pulse_privacy"
    private const val KEY_HIDE = "hide_on_lock_screen"
    private const val KEY_COVER = "cover_in_switcher"

    /** Until the app has said otherwise, amounts stay off the lock screen. */
    fun hideOnLockScreen(context: Context): Boolean = prefs(context).getBoolean(KEY_HIDE, true)

    /** The recents picture is replaced by a plain one unless turned off. */
    fun coverInSwitcher(context: Context): Boolean = prefs(context).getBoolean(KEY_COVER, true)

    fun save(context: Context, coverInSwitcher: Boolean, hideOnLockScreen: Boolean) {
        prefs(context).edit()
            .putBoolean(KEY_COVER, coverInSwitcher)
            .putBoolean(KEY_HIDE, hideOnLockScreen)
            .apply()
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

/**
 * Notification channels for notices posted while amounts are hidden. A channel marked private on
 * the lock screen is shown there in its plain public form even when the phone's own setting shows
 * all notification content. Android lets an app choose that only when it creates a channel, so
 * these sit beside the original channels instead of changing them.
 */
object PrivateChannels {
    /** CaptureNotifier's bank-text notices. */
    const val CAPTURE_LIVE = "pulse_capture_live_private"

    /** Dart's screenshot capture confirmations (lib/capture/capture_confirmation.dart). */
    const val CAPTURE = "pulse_capture_private"

    /** Dart's reminders (lib/data/local/reminders.dart). */
    const val REMINDERS = "pulse_reminders_private"

    /** The words a locked phone shows in place of a payment notice. Same as Dart's. */
    const val LOCKED_TITLE = "Payment logged"
    const val LOCKED_TEXT = "Tap to review"

    fun ensure(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.applicationContext
            .getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        create(
            nm, CAPTURE_LIVE, "New payments, hidden when locked",
            "Tells you the moment a bank text is logged. The amount shows once the phone is unlocked.",
            from = "pulse_capture_live", importance = NotificationManager.IMPORTANCE_DEFAULT,
        )
        // Names match the Dart side, so the notifications plugin never renames them.
        create(
            nm, CAPTURE, "Captured payments, hidden when locked",
            "Confirms a payment Pulse just logged",
            from = "pulse_capture", importance = NotificationManager.IMPORTANCE_LOW,
        )
        create(
            nm, REMINDERS, "Reminders, hidden when locked",
            "Document dates and fund SIPs",
            from = "pulse_reminders", importance = NotificationManager.IMPORTANCE_DEFAULT,
        )
    }

    private fun create(
        nm: NotificationManager,
        id: String,
        name: String,
        description: String,
        from: String,
        importance: Int,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (nm.getNotificationChannel(id) != null) return
        // Someone who turned the original channel down or off keeps that choice here.
        val chosen = nm.getNotificationChannel(from)?.importance ?: importance
        val ch = NotificationChannel(id, name, chosen)
        ch.description = description
        ch.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        nm.createNotificationChannel(ch)
    }
}

/**
 * `MethodChannel("pulse/privacy")`:
 * - `configure(coverInSwitcher, hideOnLockScreen)` keeps both choices and applies the recents
 *   picture setting (Android 13 and later draw a plain picture instead of the screen);
 * - `setSecure(on)` sets the window's secure flag, which keeps screenshots and screen recordings
 *   off the screens that show a recovery phrase, a statement password, the vault or a document.
 */
class PrivacyChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private var channel: MethodChannel? = MethodChannel(messenger, NAME)

    fun attach() {
        channel?.setMethodCallHandler(this)
        ensureChannels()
        applyRecents()
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "configure" -> {
                PrivacyPrefs.save(
                    activity,
                    coverInSwitcher = call.argument<Boolean>("coverInSwitcher") ?: true,
                    hideOnLockScreen = call.argument<Boolean>("hideOnLockScreen") ?: true,
                )
                ensureChannels()
                applyRecents()
                result.success(null)
            }
            "setSecure" -> {
                val on = call.argument<Boolean>("on") ?: false
                activity.runOnUiThread {
                    if (on) {
                        activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The private channels must exist before Dart posts to them. */
    private fun ensureChannels() {
        if (!PrivacyPrefs.hideOnLockScreen(activity)) return
        try {
            PrivateChannels.ensure(activity)
        } catch (_: Exception) {
            // Channels are a convenience: the original ones still work.
        }
    }

    private fun applyRecents() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.setRecentsScreenshotEnabled(!PrivacyPrefs.coverInSwitcher(activity))
        }
    }

    companion object {
        const val NAME = "pulse/privacy"
    }
}
