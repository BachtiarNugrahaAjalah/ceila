package id.bachtiar.ceila

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger

object TransactionCaptureBridge {
    const val CHANNEL_NAME = "ceila/tx_capture"
    const val CONFIRM_CHANNEL_ID = "ceila_tx_confirm"
    const val FLUTTER_PREFS = "FlutterSharedPreferences"
    const val ENABLED_KEY = "flutter.tx_capture_enabled"
    private const val STORE_PREFS = "ceila_tx_capture_store"
    private const val PENDING_KEY = "pending_transactions"
    private const val DRAFT_KEY = "draft_transaction"
    private const val LEDGER_KEY = "read_notifications"
    const val EXTRA_TX_JSON = "ceila_tx_json"
    const val EXTRA_NOTIF_ID = "ceila_notif_id"
    const val EXTRA_OPEN_DRAFT = "ceila_open_draft"
    const val ACTION_SAVE = "id.bachtiar.ceila.ACTION_SAVE_TX"
    const val ACTION_DISMISS = "id.bachtiar.ceila.ACTION_DISMISS_TX"

    private val mainHandler = Handler(Looper.getMainLooper())

    /** Each confirmation uses three request codes, so ids are three apart. */
    private val nextNotificationId = AtomicInteger(
        10_000 + ((System.currentTimeMillis() / 1000 * 3) and 0x3FFFFFFF).toInt(),
    )
    @Volatile
    private var hostChannel: MethodChannel? = null

    fun attachHostChannel(messenger: BinaryMessenger, context: Context) {
        val appContext = context.applicationContext
        val channel = MethodChannel(messenger, CHANNEL_NAME)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessGranted" -> {
                    result.success(isNotificationAccessGranted(appContext))
                }
                "openNotificationAccessSettings" -> {
                    val intent = Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    appContext.startActivity(intent)
                    result.success(true)
                }
                "hasUsageAccess" -> {
                    result.success(PaymentReminderWatcher.hasUsageAccess(appContext))
                }
                "openUsageAccessSettings" -> {
                    openUsageAccessSettings(appContext)
                    result.success(true)
                }
                "refreshPaymentReminder" -> {
                    // Turning it on must not ask about earlier visits.
                    PaymentReminderWatcher.markHandled(appContext, System.currentTimeMillis())
                    PaymentReminderWatcher.refresh(appContext)
                    result.success(null)
                }
                "getPendingTransactions" -> {
                    result.success(getPending(appContext))
                }
                "removePendingTransaction" -> {
                    call.argument<String>("id")?.let { removePending(appContext, it) }
                    result.success(null)
                }
                "consumeDraftTransaction" -> {
                    result.success(consumeDraft(appContext))
                }
                "sendTestConfirmation" -> {
                    val sample = ParsedTransaction(
                        type = "expense",
                        amount = 25000L,
                        title = "Kopi Kenangan [Uji coba]",
                        category = "Makan",
                        sourceApp = "GoPay",
                        note = "Sumber: GoPay • Simulasi notifikasi pembayaran QRIS Rp 25.000",
                    )
                    showConfirmationNotification(appContext, sample, System.currentTimeMillis())
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        hostChannel = channel
    }

    fun isEnabled(context: Context): Boolean {
        val prefs = context.applicationContext
            .getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        return prefs.getBoolean(ENABLED_KEY, false)
    }

    fun isNotificationAccessGranted(context: Context): Boolean {
        val enabled = android.provider.Settings.Secure.getString(
            context.contentResolver,
            "enabled_notification_listeners",
        ) ?: return false
        return enabled.contains(context.packageName)
    }

    private fun openUsageAccessSettings(context: Context) {
        val intent = Intent(android.provider.Settings.ACTION_USAGE_ACCESS_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            // Opens Ceila's own switch where the phone supports it.
            context.startActivity(
                Intent(intent).setData(Uri.parse("package:${context.packageName}")),
            )
        } catch (_: ActivityNotFoundException) {
            context.startActivity(intent)
        }
    }

    /** Returns false for a notification that was already read. */
    fun markRead(context: Context, sbn: StatusBarNotification, text: String): Boolean {
        val prefs = storePrefs(context)
        val ledger = NotificationLedger(
            prefs.getString(LEDGER_KEY, null),
            System.currentTimeMillis(),
        )
        val isNew = ledger.accept(sbn.packageName, sbn.key, sbn.postTime, text)
        if (isNew) prefs.edit().putString(LEDGER_KEY, ledger.save()).apply()
        return isNew
    }

    /** Fixes the moment from which notifications count, if not yet done. */
    fun prepareLedger(context: Context) {
        val prefs = storePrefs(context)
        if (prefs.contains(LEDGER_KEY)) return
        prefs.edit()
            .putString(LEDGER_KEY, NotificationLedger(null, System.currentTimeMillis()).save())
            .apply()
    }

    fun showConfirmationNotification(context: Context, tx: ParsedTransaction, paidAt: Long) {
        val appContext = context.applicationContext
        val manager = appContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureChannel(manager)

        val notifId = nextNotificationId.getAndAdd(3)
        val json = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("type", tx.type)
            put("amount", tx.amount)
            put("title", tx.title)
            put("category", tx.category)
            put("sourceApp", tx.sourceApp)
            put("note", tx.note)
            put("createdAt", paidAt)
        }.toString()

        val immutableFlag = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

        val saveIntent = Intent(appContext, TransactionActionReceiver::class.java).apply {
            action = ACTION_SAVE
            putExtra(EXTRA_TX_JSON, json)
            putExtra(EXTRA_NOTIF_ID, notifId)
        }
        val savePending = PendingIntent.getBroadcast(
            appContext,
            notifId,
            saveIntent,
            immutableFlag,
        )

        val dismissIntent = Intent(appContext, TransactionActionReceiver::class.java).apply {
            action = ACTION_DISMISS
            putExtra(EXTRA_NOTIF_ID, notifId)
        }
        val dismissPending = PendingIntent.getBroadcast(
            appContext,
            notifId + 1,
            dismissIntent,
            immutableFlag,
        )

        val openIntent = Intent(appContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_OPEN_DRAFT, true)
            putExtra(EXTRA_TX_JSON, json)
            putExtra(EXTRA_NOTIF_ID, notifId)
        }
        val openPending = PendingIntent.getActivity(
            appContext,
            notifId + 2,
            openIntent,
            immutableFlag,
        )

        val typeLabel = if (tx.type == "income") "Pemasukan" else "Pengeluaran"
        val formattedAmount = TransactionNotificationParser.formatRupiah(tx.amount)
        val header = "Simpan $typeLabel ke Ceila?"
        val shortText = "$formattedAmount • ${tx.title} (${tx.sourceApp})"
        val bigText = buildString {
            append("$typeLabel • $formattedAmount\n")
            append("Judul: ${tx.title}\n")
            append("Kategori: ${tx.category}\n")
            append("Sumber: ${tx.sourceApp}")
        }

        val notification = NotificationCompat.Builder(appContext, CONFIRM_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(header)
            .setContentText(shortText)
            .setStyle(NotificationCompat.BigTextStyle().bigText(bigText))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setContentIntent(openPending)
            .addAction(0, "Simpan", savePending)
            .addAction(0, "Abaikan", dismissPending)
            .build()

        manager.notify(notifId, notification)
    }

    fun enqueuePending(context: Context, txJson: String) {
        synchronized(this) {
            val prefs = storePrefs(context)
            val arr = JSONArray(prefs.getString(PENDING_KEY, "[]") ?: "[]")
            arr.put(JSONObject(txJson))
            prefs.edit().putString(PENDING_KEY, arr.toString()).commit()
        }
        notifyHost("onPendingTransactions")
    }

    fun saveDraft(context: Context, txJson: String) {
        synchronized(this) {
            storePrefs(context).edit().putString(DRAFT_KEY, txJson).commit()
        }
        notifyHost("onDraftTransaction")
    }

    fun getPending(context: Context): String {
        synchronized(this) {
            return storePrefs(context).getString(PENDING_KEY, "[]") ?: "[]"
        }
    }

    /** Called once the app has stored the transaction in its database. */
    fun removePending(context: Context, id: String) {
        synchronized(this) {
            val prefs = storePrefs(context)
            val queued = JSONArray(prefs.getString(PENDING_KEY, "[]") ?: "[]")
            val remaining = JSONArray()
            for (i in 0 until queued.length()) {
                val item = queued.getJSONObject(i)
                if (item.optString("id") != id) remaining.put(item)
            }
            prefs.edit().putString(PENDING_KEY, remaining.toString()).commit()
        }
    }

    fun consumeDraft(context: Context): String? {
        synchronized(this) {
            val prefs = storePrefs(context)
            val data = prefs.getString(DRAFT_KEY, null)
            if (data != null) {
                prefs.edit().remove(DRAFT_KEY).commit()
            }
            return data
        }
    }

    private fun notifyHost(method: String) {
        val channel = hostChannel ?: return
        mainHandler.post {
            try {
                channel.invokeMethod(method, null)
            } catch (_: RuntimeException) {
                // Host engine may be detached; pending data stays safely queued.
            }
        }
    }

    private fun storePrefs(context: Context): SharedPreferences {
        return context.applicationContext
            .getSharedPreferences(STORE_PREFS, Context.MODE_PRIVATE)
    }

    private fun ensureChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CONFIRM_CHANNEL_ID,
                "Konfirmasi transaksi",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Ringkasan transaksi dari notifikasi bank atau e-wallet sebelum disimpan ke Ceila"
            }
            manager.createNotificationChannel(channel)
        }
    }
}

class TransactionNotificationListenerService : NotificationListenerService() {
    /** Android calls this at boot and whenever it reconnects the listener. */
    override fun onListenerConnected() {
        TransactionCaptureBridge.prepareLedger(this)
        PaymentReminderWatcher.addHost(this, HOST)
        val waiting = try {
            activeNotifications.orEmpty()
        } catch (_: SecurityException) {
            // Disconnected again in the meantime.
            emptyArray<StatusBarNotification>()
        }
        waiting.sortedBy { it.postTime }.forEach(::read)
    }

    override fun onListenerDisconnected() {
        PaymentReminderWatcher.removeHost(this, HOST)
        requestRebind(ComponentName(this, TransactionNotificationListenerService::class.java))
    }

    override fun onDestroy() {
        PaymentReminderWatcher.removeHost(this, HOST)
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn != null) read(sbn)
    }

    private fun read(sbn: StatusBarNotification) {
        if (sbn.packageName !in TransactionNotificationParser.supportedPackages) return
        if (sbn.isOngoing) return

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()
        val body = bigText ?: extras.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty()
        if (title.isBlank() && body.isBlank()) return

        // Also while detection is off, so turning it on does not bring up old ones.
        if (!TransactionCaptureBridge.markRead(this, sbn, "$title|$body")) return
        if (!TransactionCaptureBridge.isEnabled(this)) return

        val parsed = TransactionNotificationParser.parse(sbn.packageName, title, body) ?: return
        PaymentReminderWatcher.onTransaction(this, sbn.packageName)
        PaymentReminder.cancel(this, sbn.packageName)
        TransactionCaptureBridge.showConfirmationNotification(this, parsed, sbn.postTime)
    }

    private companion object {
        const val HOST = "listener"
    }
}
