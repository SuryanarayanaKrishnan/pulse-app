package com.pulse.pulse.capture

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import com.pulse.pulse.privacy.PrivacyPrefs
import com.pulse.pulse.privacy.PrivateChannels
import java.util.Locale

/** What a bank text says, in the few words a notification has room for. */
data class CaptureSummary(
    val currency: String,
    val amount: String,
    val merchant: String?,
    val last4: String?,
    val kind: String?,
    val incoming: Boolean,
) {
    val title: String
        get() {
            val money = "$currency $amount"
            return when {
                incoming -> "Received $money"
                merchant != null -> "Logged $money at $merchant"
                else -> "Logged $money"
            }
        }

    val text: String
        get() {
            val parts = ArrayList<String>()
            val card = when {
                kind != null && last4 != null -> "$kind *$last4"
                last4 != null -> "Card *$last4"
                else -> kind
            }
            if (card != null) parts.add(card)
            parts.add("Tap to review")
            return parts.joinToString(" · ")
        }

    companion object {
        private val AMOUNT = Regex(
            "\\b(AED|USD|EUR|GBP|SAR|INR|PKR|QAR|KWD|BHD|OMR|EGP|Dhs?\\.?)\\s?(\\d[\\d,]*(?:\\.\\d{1,3})?)",
            RegexOption.IGNORE_CASE,
        )
        private val MERCHANT = Regex(
            "\\bat\\s+(.{2,40}?)(?=\\s+(?:with|on|using|via|ref|avl|avail|available|bal|balance|from|for)\\b|[.,;]|\\s\\d{1,2}[/-]|\$)",
            RegexOption.IGNORE_CASE,
        )
        private val LAST4 = Regex("(?:x|\\*|•)+\\s?(\\d{4})\\b|(?:card|a/c|acct|account)\\D{0,20}(\\d{4})\\b", RegexOption.IGNORE_CASE)
        private val INCOMING = Regex("\\b(credited|received|deposit(?:ed)?|refund(?:ed)?|salary)\\b", RegexOption.IGNORE_CASE)
        private val OUTGOING = Regex("\\b(purchase|spent|debited|withdrawn|withdrawal|paid|payment of|charged)\\b", RegexOption.IGNORE_CASE)
        private val KIND = Regex("\\b(credit|debit)\\s+card\\b", RegexOption.IGNORE_CASE)

        /** Null when the text has no amount or does not read like a payment. */
        fun parse(body: String): CaptureSummary? {
            val amount = AMOUNT.find(body) ?: return null
            val inM = INCOMING.find(body)
            val outM = OUTGOING.find(body)
            if (inM == null && outM == null) return null
            // Whichever wording comes first decides, like the Dart parser.
            val incoming = inM != null && (outM == null || inM.range.first < outM.range.first)
            val cur = amount.groupValues[1].uppercase(Locale.ROOT)
            val currency = if (cur.startsWith("DH")) "AED" else cur
            var amt = amount.groupValues[2].trimEnd('.')
            if (!amt.contains('.')) amt = "$amt.00"
            val merchant = MERCHANT.find(body)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotEmpty() }
            val m = LAST4.find(body)
            val last4 = m?.let { x -> x.groupValues.drop(1).firstOrNull { it.isNotEmpty() } }
            val kind = KIND.find(body)?.let {
                it.groupValues[1].lowercase(Locale.ROOT).replaceFirstChar { c -> c.titlecase(Locale.ROOT) } + " card"
            }
            return CaptureSummary(currency, amt, merchant, last4, kind, incoming)
        }
    }
}

/**
 * Posts "Logged AED 28.00 at BEAN & LEAF, tap to review" the moment a bank text arrives, even when
 * the app is closed. Tapping opens the review list. The text never leaves the phone.
 *
 * With "Hide amounts on the lock screen" on, the notice goes to a channel that is private on the
 * lock screen, which shows only "Payment logged, tap to review" until the phone is unlocked.
 */
object CaptureNotifier {
    private const val CHANNEL = "pulse_capture_live"

    fun notifyCaptured(context: Context, items: List<CapturedItem>) {
        val app = context.applicationContext
        val nm = app.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (!nm.areNotificationsEnabled()) return
        val hide = PrivacyPrefs.hideOnLockScreen(app)
        if (hide) PrivateChannels.ensure(app) else ensureChannel(nm)
        for (item in items) {
            val summary = CaptureSummary.parse(item.body) ?: continue
            try {
                nm.notify(item.id.hashCode() and 0x7fffffff, build(app, summary, hide))
            } catch (_: Exception) {
                // A notification is a convenience: never let it break capture.
            }
        }
    }

    private fun build(context: Context, s: CaptureSummary, hide: Boolean): Notification {
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("pulse://review"))
            .setPackage(context.packageName)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(
            context,
            0,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val channel = if (hide) PrivateChannels.CAPTURE_LIVE else CHANNEL
        val builder = newBuilder(context, channel)
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(s.title)
            .setContentText(s.text)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_STATUS)
        if (hide) {
            builder
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(
                    newBuilder(context, channel)
                        .setSmallIcon(context.applicationInfo.icon)
                        .setContentTitle(PrivateChannels.LOCKED_TITLE)
                        .setContentText(PrivateChannels.LOCKED_TEXT)
                        .setContentIntent(tap)
                        .setAutoCancel(true)
                        .setCategory(Notification.CATEGORY_STATUS)
                        .build(),
                )
        }
        return builder.build()
    }

    private fun newBuilder(context: Context, channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

    private fun ensureChannel(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (nm.getNotificationChannel(CHANNEL) != null) return
        val ch = NotificationChannel(CHANNEL, "New payments", NotificationManager.IMPORTANCE_DEFAULT)
        ch.description = "Tells you the moment a bank text is logged, with a tap to review it"
        nm.createNotificationChannel(ch)
    }
}
