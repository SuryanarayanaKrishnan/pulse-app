package com.pulse.pulse

import com.pulse.pulse.capture.CapturePlugin
import com.pulse.pulse.capture.MailAlerts
import com.pulse.pulse.privacy.PrivacyChannel
import com.pulse.pulse.widget.HomeWidgetChannel
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var capture: CapturePlugin? = null
    private var widget: HomeWidgetChannel? = null
    private var privacy: PrivacyChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        capture = CapturePlugin(this, flutterEngine.dartExecutor.binaryMessenger).also { it.attach() }
        widget = HomeWidgetChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger).also { it.attach() }
        privacy = PrivacyChannel(this, flutterEngine.dartExecutor.binaryMessenger).also { it.attach() }
        MailAlerts.attach(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onResume() {
        super.onResume()
        MailAlerts.onScreen = true
    }

    override fun onPause() {
        MailAlerts.onScreen = false
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        capture?.detach()
        capture = null
        widget?.detach()
        widget = null
        privacy?.detach()
        privacy = null
        MailAlerts.detach()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        if (capture?.onRequestPermissionsResult(requestCode, permissions, grantResults) != true) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }
}
