package id.bachtiar.ceila

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import flutter.overlay.window.flutter_overlay_window.OverlayMessengerRelayFix
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth needs a FragmentActivity to show the biometric/PIN prompt.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleDraftIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleDraftIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor,
            "ceila/overlay_bridge",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "restoreHostMessenger" -> {
                    OverlayMessengerRelayFix.restore(flutterEngine.dartExecutor)
                    result.success(null)
                }
                "cancelSnap" -> {
                    OverlayMessengerRelayFix.cancelSnapAnimation()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor,
            "ceila/screen_privacy",
        ).setMethodCallHandler { call, result ->
            if (call.method == "setSecure") {
                if (call.arguments == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        TransactionCaptureBridge.attachHostChannel(
            flutterEngine.dartExecutor,
            applicationContext,
        )
        SecureKeyStoreBridge.attach(
            flutterEngine.dartExecutor,
            applicationContext,
        )
    }

    private fun handleDraftIntent(intent: Intent?) {
        if (intent == null) return
        if (!intent.getBooleanExtra(TransactionCaptureBridge.EXTRA_OPEN_DRAFT, false)) {
            return
        }
        val notifId = intent.getIntExtra(TransactionCaptureBridge.EXTRA_NOTIF_ID, -1)
        if (notifId > 0) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(notifId)
        }
        val txJson = intent.getStringExtra(TransactionCaptureBridge.EXTRA_TX_JSON) ?: return
        intent.removeExtra(TransactionCaptureBridge.EXTRA_OPEN_DRAFT)
        TransactionCaptureBridge.saveDraft(applicationContext, txJson)
    }
}
