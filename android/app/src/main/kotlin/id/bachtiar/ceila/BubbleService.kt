package id.bachtiar.ceila

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Point
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.Log
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.Toast
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import kotlin.math.hypot

/**
 * Keeps the floating icon on screen.
 *
 * The icon is a plain Android view, so it needs neither the app nor a Flutter
 * engine to be running. Tapping it opens [BubbleMenu], which leads to
 * [QuickAddPanel].
 */
class BubbleService : Service() {
    companion object {
        private const val TAG = "CeilaBubble"
        private const val ACTION_STOP = "id.bachtiar.ceila.STOP_BUBBLE"
        private const val CHANNEL_ID = "ceila_bubble"
        private const val NOTIFICATION_ID = 4601
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val ENABLED_KEY = "flutter.overlay_enabled"
        private const val DOCK_PREFS = "ceila_bubble"
        private const val IDLE_DELAY_MS = 6_000L
        private const val MOVE_MS = 220L
        private const val MESSAGE_MS = 20_000L
        private const val REMINDER_HOST = "bubble"

        /** Window side; the 52dp icon leaves 6dp around it for its shadow. */
        private const val WINDOW_DP = 64
        private const val ICON_DP = 52
        private const val TARGET_DP = 64
        private const val TARGET_RADIUS_DP = 72

        private var instance: BubbleService? = null

        val isRunning: Boolean
            get() = instance != null

        /** Tells the app, when it is open, that the user removed the icon. */
        var onStoppedByUser: (() -> Unit)? = null

        fun start(context: Context) {
            ContextCompat.startForegroundService(
                context,
                Intent(context, BubbleService::class.java),
            )
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, BubbleService::class.java))
        }

        /** Called when the app's own Flutter engine is gone. */
        fun onAppClosed() {
            instance?.panel?.restorePreferences()
        }

        /**
         * Asks about a payment next to the icon.
         *
         * Returns false if the icon is not on screen to do so.
         */
        fun showPaymentMessage(packageName: String, app: String): Boolean =
            instance?.showMessage(packageName, app) ?: false

        fun hidePaymentMessage(packageName: String) {
            instance?.let { if (it.messagePackage == packageName) it.hideMessage() }
        }

        fun isEnabled(context: Context): Boolean =
            context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                .getBoolean(ENABLED_KEY, false)
    }

    private val handler = Handler(Looper.getMainLooper())
    private val tuck = Runnable { settle(tucked = true) }
    private lateinit var windowManager: WindowManager
    private lateinit var params: WindowManager.LayoutParams
    private var bubble: FrameLayout? = null
    private var target: ImageView? = null
    private var message: BubbleMessage? = null
    private var messagePackage: String? = null
    private val messageTimeout = Runnable { hideMessage() }
    private var animator: ValueAnimator? = null
    private var panel: QuickAddPanel? = null
    private var menu: BubbleMenu? = null
    private var dock = BubbleDock(left = false, heightFraction = 0.68f)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(WindowManager::class.java)
        val prefs = getSharedPreferences(DOCK_PREFS, MODE_PRIVATE)
        dock = BubbleDock(
            prefs.getBoolean("left", dock.left),
            prefs.getFloat("height", dock.heightFraction),
        )
    }

    /** [intent] is null when Android restarts the service after killing it. */
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopByUser()
            return START_NOT_STICKY
        }
        if (!enterForeground() || !showBubble()) {
            stopSelf()
            return START_NOT_STICKY
        }
        instance = this
        PaymentReminderWatcher.addHost(this, REMINDER_HOST)
        // After a restart memory is short, so wait for the first tap instead.
        if (intent != null) handler.postDelayed({ panel().warmUp() }, 1_500)
        return START_STICKY
    }

    override fun onDestroy() {
        instance = null
        PaymentReminderWatcher.removeHost(this, REMINDER_HOST)
        hideMessage()
        menu?.close()
        handler.removeCallbacksAndMessages(null)
        animator?.cancel()
        panel?.destroy()
        panel = null
        removeTarget()
        bubble?.let(::removeWindow)
        bubble = null
        super.onDestroy()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        hideMessage()
        // Its size was made for the old screen.
        menu?.close()
        settle(tucked = false, animate = false)
    }

    private fun enterForeground(): Boolean {
        val manager = getSystemService(NotificationManager::class.java)
        manager.deleteNotificationChannel("Overlay Channel")
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Floating icon",
                NotificationManager.IMPORTANCE_LOW,
            ),
        )
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this,
            1,
            Intent(this, BubbleService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Floating icon aktif")
            .setContentText("Ketuk untuk membuka Ceila")
            .setSmallIcon(R.drawable.ic_ceila_mark)
            .setContentIntent(open)
            .addAction(0, "Matikan", stop)
            .setOngoing(true)
            .setSilent(true)
            .build()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
        } else {
            0
        }
        return try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
            true
        } catch (error: IllegalStateException) {
            // Android refuses this while the app is in the background.
            Log.w(TAG, "Foreground start refused", error)
            false
        }
    }

    private fun showBubble(): Boolean {
        if (bubble != null) return true
        if (!Settings.canDrawOverlays(this)) return false
        val icon = ImageView(this).apply {
            setImageResource(R.drawable.ic_bubble)
            setBackgroundResource(R.drawable.bubble_shape)
            elevation = dp(4).toFloat()
        }
        val view = FrameLayout(this).apply {
            clipToPadding = false
            clipChildren = false
            contentDescription = "Ceila, buka menu"
            addView(icon, FrameLayout.LayoutParams(dp(ICON_DP), dp(ICON_DP), Gravity.CENTER))
            setOnClickListener { openMenu() }
            setOnTouchListener(DragListener(icon))
            // Otherwise a tap near the edge is taken as the back gesture.
            addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ ->
                v.systemGestureExclusionRects = listOf(Rect(0, 0, v.width, v.height))
            }
        }
        val (x, y) = BubbleGeometry.position(dock, dp(WINDOW_DP), area())
        params = overlayParams(dp(WINDOW_DP)).also {
            it.x = x
            it.y = y
        }
        return try {
            windowManager.addView(view, params)
            bubble = view
            scheduleTuck()
            true
        } catch (error: RuntimeException) {
            // The permission can be withdrawn between the check and here.
            Log.w(TAG, "Bubble window refused", error)
            false
        }
    }

    private fun overlayParams(size: Int) = WindowManager.LayoutParams(
        size,
        size,
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
            WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
        PixelFormat.TRANSLUCENT,
    ).apply {
        gravity = Gravity.TOP or Gravity.LEFT
        useWholeScreen()
    }

    private fun panel(): QuickAddPanel = panel ?: QuickAddPanel(
        context = this,
        windowManager = windowManager,
        onClosed = ::showBubbleAgain,
    ).also { panel = it }

    private fun menu(): BubbleMenu = menu ?: BubbleMenu(
        context = this,
        windowManager = windowManager,
        area = ::area,
        onQuickAdd = { openPanel() },
        onTurnOff = {
            Toast.makeText(
                applicationContext,
                "Floating icon dimatikan. Nyalakan lagi di Pengaturan Ceila.",
                Toast.LENGTH_LONG,
            ).show()
            stopByUser()
        },
        onClosed = ::showBubbleAgain,
    ).also { menu = it }

    private fun showBubbleAgain() {
        bubble?.visibility = View.VISIBLE
        settle(tucked = false, animate = false)
    }

    private fun openMenu() {
        hideMessage()
        handler.removeCallbacks(tuck)
        if (menu().open()) bubble?.visibility = View.GONE
    }

    /** [paymentTitle] starts an expense with that title. */
    private fun openPanel(paymentTitle: String? = null) {
        hideMessage()
        handler.removeCallbacks(tuck)
        if (panel().open(paymentTitle)) bubble?.visibility = View.GONE
    }

    private fun showMessage(packageName: String, app: String): Boolean {
        val icon = bubble ?: return false
        if (icon.visibility != View.VISIBLE || !Settings.canDrawOverlays(this)) return false
        hideMessage()
        val card = BubbleMessage(
            this,
            PaymentReminder.question(app),
            onYes = { openPanel(PaymentReminder.entryTitle(app)) },
            onNo = { hideMessage() },
        )
        card.measure(View.MeasureSpec.UNSPECIFIED, View.MeasureSpec.UNSPECIFIED)
        val size = dp(WINDOW_DP)
        val area = area()
        val (x, y) = BubbleGeometry.messagePosition(
            BubbleGeometry.position(dock, size, area),
            size,
            dock.left,
            card.measuredWidth,
            card.measuredHeight,
            area,
        )
        val cardParams = overlayParams(size).also {
            it.width = card.measuredWidth
            it.height = card.measuredHeight
            it.x = x
            it.y = y
        }
        try {
            windowManager.addView(card, cardParams)
        } catch (error: RuntimeException) {
            Log.w(TAG, "Message window refused", error)
            return false
        }
        message = card
        messagePackage = packageName
        settle(tucked = false)
        handler.postDelayed(messageTimeout, MESSAGE_MS)
        return true
    }

    private fun hideMessage() {
        handler.removeCallbacks(messageTimeout)
        val card = message ?: return
        message = null
        messagePackage = null
        removeWindow(card)
        if (bubble != null) scheduleTuck()
    }

    private fun stopByUser() {
        getSharedPreferences(FLUTTER_PREFS, MODE_PRIVATE)
            .edit().putBoolean(ENABLED_KEY, false).apply()
        onStoppedByUser?.invoke()
        stopSelf()
    }

    private fun scheduleTuck() {
        handler.removeCallbacks(tuck)
        if (message == null) handler.postDelayed(tuck, IDLE_DELAY_MS)
    }

    /** Moves the bubble to its side; [tucked] dims it and hides a quarter. */
    private fun settle(tucked: Boolean, animate: Boolean = true) {
        val view = bubble ?: return
        animator?.cancel()
        val (toX, toY) = BubbleGeometry.position(dock, dp(WINDOW_DP), area(), tucked)
        view.animate().alpha(if (tucked) 0.6f else 1f).setDuration(MOVE_MS).start()
        if (!tucked) scheduleTuck()
        if (!animate) {
            moveTo(toX, toY)
            return
        }
        val fromX = params.x
        val fromY = params.y
        animator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = MOVE_MS
            interpolator = DecelerateInterpolator()
            addUpdateListener {
                val f = it.animatedValue as Float
                moveTo(fromX + ((toX - fromX) * f).toInt(), fromY + ((toY - fromY) * f).toInt())
            }
            start()
        }
    }

    private fun moveTo(x: Int, y: Int) {
        val view = bubble ?: return
        params.x = x
        params.y = y
        if (view.isAttachedToWindow) windowManager.updateViewLayout(view, params)
    }

    private fun screen(): Point {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = windowManager.maximumWindowMetrics.bounds
            return Point(bounds.width(), bounds.height())
        }
        @Suppress("DEPRECATION")
        return Point().also { windowManager.defaultDisplay.getRealSize(it) }
    }

    /** The screen without status bar, navigation bar, and camera cutout. */
    private fun area(): BubbleArea {
        val screen = screen()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val insets = windowManager.maximumWindowMetrics.windowInsets
                .getInsetsIgnoringVisibility(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
                )
            return BubbleArea(
                insets.left,
                insets.top,
                screen.x - insets.right,
                screen.y - insets.bottom,
            )
        }
        return BubbleArea(0, dp(28), screen.x, screen.y - dp(48))
    }

    private fun targetCenter(): Pair<Int, Int> {
        val area = area()
        return (area.left + area.right) / 2 to area.bottom - dp(24 + TARGET_DP / 2)
    }

    private fun showTarget() {
        if (target != null) return
        val view = ImageView(this).apply {
            setImageResource(R.drawable.ic_bubble_close)
            setBackgroundResource(R.drawable.bubble_target)
            scaleType = ImageView.ScaleType.CENTER
        }
        val (centerX, centerY) = targetCenter()
        val targetParams = overlayParams(dp(TARGET_DP)).apply {
            x = centerX - dp(TARGET_DP) / 2
            y = centerY - dp(TARGET_DP) / 2
            flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        }
        try {
            windowManager.addView(view, targetParams)
            target = view
        } catch (error: RuntimeException) {
            Log.w(TAG, "Dismiss target refused", error)
        }
    }

    private fun removeTarget() {
        target?.let(::removeWindow)
        target = null
    }

    private fun removeWindow(view: View) {
        if (view.isAttachedToWindow) windowManager.removeViewImmediate(view)
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private inner class DragListener(private val icon: View) : View.OnTouchListener {
        private val slop = ViewConfiguration.get(this@BubbleService).scaledTouchSlop
        private var downX = 0f
        private var downY = 0f
        private var startX = 0
        private var startY = 0
        private var dragging = false
        private var onTarget = false

        // Taps are forwarded to performClick below.
        @SuppressLint("ClickableViewAccessibility")
        override fun onTouch(view: View, event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    handler.removeCallbacks(tuck)
                    animator?.cancel()
                    dragging = false
                    onTarget = false
                    downX = event.rawX
                    downY = event.rawY
                    startX = params.x
                    startY = params.y
                    view.animate().alpha(1f).setDuration(80).start()
                    icon.animate().scaleX(0.9f).scaleY(0.9f).setDuration(80).start()
                }

                MotionEvent.ACTION_MOVE -> drag(event)

                MotionEvent.ACTION_UP -> {
                    release()
                    when {
                        !dragging -> view.performClick()
                        onTarget -> stopByUser()
                        else -> park()
                    }
                }

                MotionEvent.ACTION_CANCEL -> {
                    release()
                    if (dragging) park() else settle(tucked = false)
                }
            }
            return true
        }

        private fun drag(event: MotionEvent) {
            val dx = event.rawX - downX
            val dy = event.rawY - downY
            if (!dragging) {
                if (hypot(dx, dy) < slop) return
                dragging = true
                hideMessage()
                handler.removeCallbacks(tuck)
                showTarget()
            }
            val half = dp(WINDOW_DP) / 2
            val x = startX + dx.toInt()
            val y = startY + dy.toInt()
            val center = targetCenter()
            val nowOnTarget = target != null &&
                BubbleGeometry.isOnTarget(x + half, y + half, center, dp(TARGET_RADIUS_DP))
            if (nowOnTarget != onTarget) {
                onTarget = nowOnTarget
                target?.isActivated = onTarget
            }
            // Holding it on the target shows that letting go turns it off.
            if (onTarget) moveTo(center.first - half, center.second - half) else moveTo(x, y)
        }

        private fun release() {
            icon.animate().scaleX(1f).scaleY(1f).setDuration(120).start()
            removeTarget()
        }

        private fun park() {
            dock = BubbleGeometry.dock(params.x, params.y, dp(WINDOW_DP), area())
            getSharedPreferences(DOCK_PREFS, MODE_PRIVATE).edit()
                .putBoolean("left", dock.left)
                .putFloat("height", dock.heightFraction)
                .apply()
            settle(tucked = false)
        }
    }
}

/** Uses the same origin (the physical screen corner) in every orientation. */
internal fun WindowManager.LayoutParams.useWholeScreen() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        layoutInDisplayCutoutMode =
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        fitInsetsTypes = 0
    } else {
        layoutInDisplayCutoutMode =
            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
    }
}
