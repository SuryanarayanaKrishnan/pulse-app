package com.pulse.pulse.widget

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** `MethodChannel("pulse/home_widget")`: `update(json)` stores the text and redraws. */
class HomeWidgetChannel(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "pulse/home_widget")

    fun attach() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val json = call.arguments as? String
                    if (json == null) {
                        result.error("bad_args", "update expects a JSON string", null)
                        return@setMethodCallHandler
                    }
                    try {
                        WidgetStore.write(context, json)
                        PulseWidgetProvider.refreshAll(context)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("bad_json", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach() = channel.setMethodCallHandler(null)
}
