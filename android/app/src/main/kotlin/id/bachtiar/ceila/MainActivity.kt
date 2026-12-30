package id.bachtiar.ceila

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth needs a FragmentActivity to show the biometric/PIN prompt.
class MainActivity : FlutterFragmentActivity() {
    private var permissionResult: MethodChannel.Result? = null
    private val overlaySettings =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            permissionResult?.success(Settings.canDrawOverlays(this))
            permissionResult = null
        }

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
        attachBubbleChannel(flutterEngine)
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        BubbleService.onStoppedByUser = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        super.onDestroy()
        BubbleService.onAppClosed()
    }

    private fun attachBubbleChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(flutterEngine.dartExecutor, "ceila/bubble")
        BubbleService.onStoppedByUser = { channel.invokeMethod("stopped", null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> result.success(Settings.canDrawOverlays(this))
                "requestPermission" -> {
                    permissionResult?.success(false)
                    permissionResult = result
                    overlaySettings.launch(
                        Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName"),
                        ),
                    )
                }
                "isActive" -> result.success(BubbleService.isRunning)
                "show" -> try {
                    BubbleService.start(this)
                    result.success(null)
                } catch (error: IllegalStateException) {
                    result.error("START_REFUSED", error.message, null)
                }
                "stop" -> {
                    BubbleService.stop(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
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
