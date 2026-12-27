package io.github.openkebabbrot.open_remote_app

import android.view.KeyEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var device: MethodChannel? = null
    private var captureVolume = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        device = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "open_remote/device")
        device?.setMethodCallHandler { call, result ->
            if (call.method == "configure") {
                captureVolume = call.argument<Boolean>("captureVolume") == true
                if (call.argument<Boolean>("keepScreenOn") == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val up = event.keyCode == KeyEvent.KEYCODE_VOLUME_UP
        if (captureVolume && (up || event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                device?.invokeMethod("volumeKey", mapOf("up" to up, "repeat" to (event.repeatCount > 0)))
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }
}
