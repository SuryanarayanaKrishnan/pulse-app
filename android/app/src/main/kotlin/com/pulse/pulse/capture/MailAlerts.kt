package com.pulse.pulse.capture

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkInfo
import androidx.work.WorkManager
import dev.fluttercommunity.workmanager.BackgroundWorker
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * "An email just arrived" (#755): the alert of a mail app starts one check of the connected Gmail.
 *
 * Only the alert's app is looked at. Its title and text are never read, stored or passed on: Pulse
 * then reads the mailbox itself, the way it does when it is opened.
 */
object MailAlerts {
    /** Mail apps that can hold a Gmail account. */
    private val MAIL_PACKAGES = setOf(
        "com.google.android.gm",
        "com.google.android.gm.lite",
        "com.samsung.android.email.provider",
        "com.microsoft.office.outlook",
    )

    /** What `cmd notification post` alerts come from: lets the emulator test send one. */
    private const val SHELL = "com.android.shell"

    /** Same id as `mailCheckTaskId` in lib/data/mail_background.dart. */
    const val TASK = "pulse.mail.check"
    private const val TAG = "PulseMailAlert"

    private const val PREFS = "pulse_mail_alerts"
    private const val KEY_CONNECTED = "connected"

    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    private var channel: MethodChannel? = null

    /** True while Pulse is on screen: the running app does the check. */
    @Volatile
    var onScreen = false

    fun attach(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        channel = MethodChannel(messenger, "pulse/mail_check").also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "setConnected") {
                    setConnected(app, call.arguments as? Boolean ?: false)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        onScreen = false
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun setConnected(context: Context, connected: Boolean) {
        prefs(context).edit().putBoolean(KEY_CONNECTED, connected).apply()
        if (!connected) WorkManager.getInstance(context).cancelUniqueWork(TASK)
    }

    fun isMailApp(context: Context, pkg: String): Boolean =
        pkg in MAIL_PACKAGES || (pkg == SHELL && debuggable(context))

    private fun debuggable(context: Context) =
        context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0

    /** A mail app posted an alert. Does nothing unless a mailbox is connected. */
    fun arrived(context: Context) {
        val app = context.applicationContext
        if (!prefs(app).getBoolean(KEY_CONNECTED, false)) return
        main.post {
            val open = channel
            if (onScreen && open != null) {
                open.invokeMethod("check", null)
            } else {
                worker.execute { enqueue(app) }
            }
        }
    }

    /**
     * One job at most waits; another may be running. A second alert while one waits needs nothing:
     * the waiting check will see that email too.
     */
    private fun enqueue(app: Context) {
        try {
            val wm = WorkManager.getInstance(app)
            val waiting = wm.getWorkInfosForUniqueWork(TASK).get()
                .any { it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.BLOCKED }
            if (waiting) return
            val request = OneTimeWorkRequest.Builder(BackgroundWorker::class.java)
                .setInputData(Data.Builder().putString(BackgroundWorker.DART_TASK_KEY, TASK).build())
                .setConstraints(
                    Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build(),
                )
                .apply {
                    // Before Android 12 an expedited job must show a notification of its own;
                    // there a normal job starts just as fast while the phone is awake.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                    }
                }
                .build()
            wm.enqueueUniqueWork(TASK, ExistingWorkPolicy.APPEND_OR_REPLACE, request)
            if (debuggable(app)) Log.i(TAG, "check queued")
        } catch (e: Exception) {
            // The periodic job and the next open still read the mailbox.
            Log.w(TAG, "check not queued: ${e.javaClass.simpleName}")
        }
    }
}
