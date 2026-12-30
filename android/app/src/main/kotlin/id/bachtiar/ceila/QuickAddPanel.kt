package id.bachtiar.ceila

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.PixelFormat
import android.os.Build
import android.util.Log
import android.view.KeyEvent
import android.view.WindowManager
import android.widget.FrameLayout
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin

/**
 * Full-screen window with the Flutter quick-add panel (`overlayMain`).
 *
 * The engine outlives the window, so the panel opens quickly and keeps an
 * unfinished note.
 */
class QuickAddPanel(
    private val context: Context,
    private val windowManager: WindowManager,
    private val onClosed: () -> Unit,
) {
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var flutterView: FlutterView? = null
    private var window: PanelWindow? = null

    fun warmUp() {
        engine()
    }

    /**
     * Registers shared_preferences again.
     *
     * The plugin keeps one instance for the whole process and drops it when any
     * engine is destroyed, so closing the app would break the settings here and
     * in the hourly reminder check.
     */
    fun restorePreferences() {
        val plugins = engine?.plugins ?: return
        plugins.remove(SharedPreferencesPlugin::class.java)
        plugins.add(SharedPreferencesPlugin())
    }

    fun open(): Boolean {
        if (window != null) return true
        val engine = engine()
        val texture = FlutterTextureView(context).apply { isOpaque = false }
        val view = FlutterView(context, texture)
        val root = PanelWindow(context) { channel?.invokeMethod("back", null) }
        root.addView(view)
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT,
        ).apply {
            @Suppress("DEPRECATION")
            softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
            useWholeScreen()
        }
        try {
            windowManager.addView(root, params)
        } catch (error: RuntimeException) {
            Log.w("CeilaBubble", "Panel window refused", error)
            return false
        }
        window = root
        flutterView = view
        view.attachToFlutterEngine(engine)
        engine.lifecycleChannel.appIsResumed()
        view.requestFocus()
        channel?.invokeMethod("open", null)
        return true
    }

    fun close() {
        val root = window ?: return
        window = null
        flutterView?.detachFromFlutterEngine()
        flutterView = null
        engine?.lifecycleChannel?.appIsPaused()
        if (root.isAttachedToWindow) windowManager.removeViewImmediate(root)
        onClosed()
    }

    fun destroy() {
        flutterView?.detachFromFlutterEngine()
        flutterView = null
        window?.let { if (it.isAttachedToWindow) windowManager.removeViewImmediate(it) }
        window = null
        channel?.setMethodCallHandler(null)
        channel = null
        engine?.destroy()
        engine = null
    }

    private fun engine(): FlutterEngine = engine ?: FlutterEngine(context.applicationContext)
        .also { created ->
            engine = created
            channel = MethodChannel(created.dartExecutor, "ceila/bubble_panel").apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "close") {
                        result.success(null)
                        close()
                    } else {
                        result.notImplemented()
                    }
                }
            }
            created.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    "overlayMain",
                ),
            )
        }

    /** Reports back presses, which a window outside an activity must catch. */
    @SuppressLint("ViewConstructor")
    private class PanelWindow(
        context: Context,
        private val onBack: () -> Unit,
    ) : FrameLayout(context) {
        private var callback: Any? = null

        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val back = OnBackInvokedCallback { onBack() }
                callback = back
                findOnBackInvokedDispatcher()?.registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                    back,
                )
            }
        }

        override fun onDetachedFromWindow() {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                (callback as? OnBackInvokedCallback)?.let {
                    findOnBackInvokedDispatcher()?.unregisterOnBackInvokedCallback(it)
                }
                callback = null
            }
            super.onDetachedFromWindow()
        }

        override fun dispatchKeyEvent(event: KeyEvent): Boolean {
            if (event.keyCode != KeyEvent.KEYCODE_BACK) return super.dispatchKeyEvent(event)
            if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) onBack()
            return true
        }
    }
}
