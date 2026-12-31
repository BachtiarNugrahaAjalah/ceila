package id.bachtiar.ceila

import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.util.Log

/**
 * Notices when the user leaves a payment app that sent no notification.
 *
 * It only sees which app is in front, never what is on the screen. It runs
 * while the notification listener or the floating icon is alive. Everything
 * except the usage query happens on the main thread.
 */
object PaymentReminderWatcher {
    private const val TAG = "CeilaPayReminder"
    private const val REMINDER_KEY = "flutter.payment_reminder_enabled"
    private const val POLL_MS = 5_000L
    private const val PREFS = "ceila_payment_reminder"
    private const val HANDLED_KEY = "handled_until"

    private class Event(val type: Int, val packageName: String, val time: Long)

    private val main = Handler(Looper.getMainLooper())
    private val hosts = mutableSetOf<Any>()
    private var worker: HandlerThread? = null
    private var workerHandler: Handler? = null
    private var appContext: Context? = null
    private var tracker: PaymentSessionTracker? = null
    private var lastEventAt = 0L
    private val poll = Runnable { query() }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            workerHandler?.removeCallbacks(poll)
            if (intent.action != Intent.ACTION_SCREEN_OFF) workerHandler?.post(poll)
        }
    }

    fun addHost(context: Context, host: Any) {
        hosts += host
        refresh(context)
    }

    fun removeHost(context: Context, host: Any) {
        hosts -= host
        refresh(context)
    }

    /** Starts or stops watching after a setting or a host has changed. */
    fun refresh(context: Context) {
        val app = context.applicationContext
        val wanted = hosts.isNotEmpty() && isEnabled(app) && hasUsageAccess(app)
        if (wanted == (worker != null)) return
        if (wanted) start(app) else stop(app)
    }

    fun onTransaction(context: Context, packageName: String) {
        tracker?.onTransaction(packageName)
        markHandled(context, System.currentTimeMillis())
    }

    /** Visits up to [time] need no reminder, also after a restart. */
    fun markHandled(context: Context, time: Long) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putLong(HANDLED_KEY, time).apply()
    }

    fun hasUsageAccess(context: Context): Boolean {
        val ops = context.getSystemService(AppOpsManager::class.java)
        return ops.unsafeCheckOpNoThrow(
            AppOpsManager.OPSTR_GET_USAGE_STATS,
            Process.myUid(),
            context.packageName,
        ) == AppOpsManager.MODE_ALLOWED
    }

    private fun isEnabled(context: Context): Boolean =
        TransactionCaptureBridge.isEnabled(context) &&
            context.getSharedPreferences(
                TransactionCaptureBridge.FLUTTER_PREFS,
                Context.MODE_PRIVATE,
            ).getBoolean(REMINDER_KEY, false)

    private fun start(context: Context) {
        appContext = context
        tracker = PaymentSessionTracker(
            TransactionNotificationParser.paymentPackages,
            context.packageName,
        )
        // Android may have stopped Ceila while a payment app was open, so look
        // back for a visit that began before this start.
        lastEventAt = maxOf(
            System.currentTimeMillis() - PaymentSessionTracker.STALE_MS,
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getLong(HANDLED_KEY, 0),
        )
        val thread = HandlerThread("ceila-usage", Process.THREAD_PRIORITY_BACKGROUND)
        thread.start()
        worker = thread
        workerHandler = Handler(thread.looper).also { it.post(poll) }
        context.registerReceiver(
            screenReceiver,
            IntentFilter().apply {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
            },
        )
    }

    private fun stop(context: Context) {
        context.unregisterReceiver(screenReceiver)
        workerHandler?.removeCallbacksAndMessages(null)
        worker?.quitSafely()
        worker = null
        workerHandler = null
        tracker = null
    }

    /** Runs on the worker thread. */
    private fun query() {
        val context = appContext ?: return
        // With the screen off or locked, events wait until the user is back.
        if (!context.getSystemService(PowerManager::class.java).isInteractive) return
        if (!context.getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
            val since = lastEventAt
            val events = try {
                readEvents(context, since)
            } catch (error: RuntimeException) {
                Log.w(TAG, "Usage query failed", error)
                emptyList()
            }
            events.lastOrNull()?.let { lastEventAt = it.time }
            main.post { handle(events) }
        }
        workerHandler?.let {
            it.removeCallbacks(poll)
            it.postDelayed(poll, POLL_MS)
        }
    }

    private fun readEvents(context: Context, since: Long): List<Event> {
        val stats = context.getSystemService(UsageStatsManager::class.java)
        val result = stats.queryEvents(since + 1, System.currentTimeMillis() + 1)
            ?: return emptyList()
        val events = mutableListOf<Event>()
        val event = UsageEvents.Event()
        while (result.getNextEvent(event)) {
            if (event.eventType == UsageEvents.Event.ACTIVITY_RESUMED ||
                event.eventType == UsageEvents.Event.SCREEN_NON_INTERACTIVE
            ) {
                events += Event(event.eventType, event.packageName.orEmpty(), event.timeStamp)
            }
        }
        return events
    }

    private fun handle(events: List<Event>) {
        val context = appContext ?: return
        val tracker = tracker ?: return
        for (event in events) {
            if (event.type == UsageEvents.Event.SCREEN_NON_INTERACTIVE) {
                tracker.onScreenOff(event.time)
            } else {
                tracker.onForeground(event.packageName, event.time)
            }
        }
        for (visit in tracker.takeDue(System.currentTimeMillis())) {
            PaymentReminder.show(context, visit)
            markHandled(context, visit.leftAt)
        }
    }
}
