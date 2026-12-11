package com.pulse.pulse.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import com.pulse.pulse.MainActivity
import com.pulse.pulse.R
import org.json.JSONObject

/**
 * The Home Screen widget: today's safe-to-spend number, the next card bill and
 * which card to use. Flutter works out every line (lib/data/widget_snapshot.dart)
 * and hands it over `MethodChannel("pulse/home_widget")`; this class only lays
 * the text out. Nothing here reads the ledger.
 */
class PulseWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = render(context, WidgetStore.read(context))
        for (id in ids) manager.updateAppWidget(id, views)
    }

    companion object {
        /** Redraws every placed widget with the stored snapshot. */
        fun refreshAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PulseWidgetProvider::class.java))
            if (ids.isEmpty()) return
            val views = render(context, WidgetStore.read(context))
            for (id in ids) manager.updateAppWidget(id, views)
        }

        internal fun render(context: Context, snapshot: JSONObject?): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_pulse)
            val open = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(
                    context, 0, open,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )

            if (snapshot == null) {
                views.setTextViewText(R.id.widget_headline, "Safe to spend today")
                views.setViewVisibility(R.id.widget_amount, View.GONE)
                views.setTextViewText(R.id.widget_caption, "Open Pulse to set up today’s number")
                views.setViewVisibility(R.id.widget_due, View.GONE)
                views.setViewVisibility(R.id.widget_picks, View.GONE)
                views.setViewVisibility(R.id.widget_updated, View.GONE)
                return views
            }

            views.setTextViewText(R.id.widget_headline, snapshot.optString("headline"))
            setOrHide(views, R.id.widget_amount, snapshot.optString("amount"))
            setOrHide(views, R.id.widget_caption, snapshot.optString("caption"))
            setOrHide(views, R.id.widget_due, snapshot.optString("dueLine"))
            val picks = snapshot.optJSONArray("picks")
            val lines = buildList {
                if (picks != null) for (i in 0 until picks.length()) add(picks.optString(i))
            }.filter { it.isNotBlank() }
            setOrHide(views, R.id.widget_picks, lines.joinToString("\n"))
            setOrHide(views, R.id.widget_updated, snapshot.optString("updated"))
            return views
        }

        private fun setOrHide(views: RemoteViews, id: Int, text: String) {
            if (text.isBlank()) {
                views.setViewVisibility(id, View.GONE)
            } else {
                views.setViewVisibility(id, View.VISIBLE)
                views.setTextViewText(id, text)
            }
        }
    }
}

/** The last snapshot Flutter sent, kept so the widget can draw while the app is closed. */
object WidgetStore {
    private const val PREFS = "pulse_home_widget"
    private const val KEY = "snapshot"

    fun write(context: Context, json: String) {
        // Parse first: a bad payload must never replace a good one.
        JSONObject(json)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
    }

    fun read(context: Context): JSONObject? {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null) ?: return null
        return try { JSONObject(raw) } catch (_: Exception) { null }
    }
}
