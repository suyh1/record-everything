package io.github.suyh1.record_everything

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var widgetChannel: MethodChannel? = null
    private var pendingTarget: String? = null
    private val readingOverlayBridge by lazy { BookOverlayBridge(this) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        readWidgetTarget(intent)
        readingOverlayBridge.configure(flutterEngine)
        widgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "record_everything/reading_widget"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeLaunchTarget" -> {
                        val target = pendingTarget
                        pendingTarget = null
                        result.success(target)
                    }
                    "updateSnapshot" -> {
                        val snapshot = call.arguments as? String
                        if (snapshot == null) {
                            result.error("invalid_snapshot", "Missing reading snapshot", null)
                        } else {
                            ReadingWidgetProvider.storeSnapshot(this, snapshot)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun readWidgetTarget(intent: Intent?): Boolean {
        if (intent?.action != ReadingWidgetProvider.OPEN_WIDGET) return false
        val target = intent.getStringExtra(ReadingWidgetProvider.TARGET)
        if (target != "shelf" && target != "stats") return false
        intent.removeExtra(ReadingWidgetProvider.TARGET)
        pendingTarget = target
        return true
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        readingOverlayBridge.receive(intent)
        if (readWidgetTarget(intent)) {
            widgetChannel?.invokeMethod("launchTargetAvailable", null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        readingOverlayBridge.detach()
        widgetChannel?.setMethodCallHandler(null)
        widgetChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
