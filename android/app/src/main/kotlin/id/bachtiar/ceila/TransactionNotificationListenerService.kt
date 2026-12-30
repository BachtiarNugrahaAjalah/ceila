package id.bachtiar.ceila

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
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
import java.util.concurrent.ConcurrentHashMap

object TransactionCaptureBridge {
    const val CHANNEL_NAME = "ceila/tx_capture"
    const val CONFIRM_CHANNEL_ID = "ceila_tx_confirm"
    const val FLUTTER_PREFS = "FlutterSharedPreferences"
    const val ENABLED_KEY = "flutter.tx_capture_enabled"
    private const val STORE_PREFS = "ceila_tx_capture_store"
    private const val PENDING_KEY = "pending_transactions"
    private const val DRAFT_KEY = "draft_transaction"
    const val EXTRA_TX_JSON = "ceila_tx_json"
    const val EXTRA_NOTIF_ID = "ceila_notif_id"
    const val EXTRA_OPEN_DRAFT = "ceila_open_draft"
    const val ACTION_SAVE = "id.bachtiar.ceila.ACTION_SAVE_TX"
    const val ACTION_DISMISS = "id.bachtiar.ceila.ACTION_DISMISS_TX"

    private val mainHandler = Handler(Looper.getMainLooper())
    private val recentSignatures = ConcurrentHashMap<String, Long>()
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
                    showConfirmationNotification(appContext, sample)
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

    fun isDuplicate(signature: String): Boolean {
        val now = System.currentTimeMillis()
        recentSignatures.entries.removeIf { now - it.value > 60_000L }
        val prev = recentSignatures.put(signature, now)
        return prev != null && (now - prev) < 60_000L
    }

    fun showConfirmationNotification(context: Context, tx: ParsedTransaction) {
        val appContext = context.applicationContext
        val manager = appContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureChannel(manager)

        val notifId = (System.currentTimeMillis() and 0x7FFFFFFF).toInt().coerceAtLeast(10_000)
        val json = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("type", tx.type)
            put("amount", tx.amount)
            put("title", tx.title)
            put("category", tx.category)
            put("sourceApp", tx.sourceApp)
            put("note", tx.note)
            put("createdAt", System.currentTimeMillis())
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
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (sbn.packageName == packageName) return
        if (sbn.isOngoing) return
        if (!TransactionCaptureBridge.isEnabled(this)) return

        val extras = sbn.notification?.extras ?: return
        val title = extras.getCharSequence(android.app.Notification.EXTRA_TITLE)?.toString().orEmpty()
        val bigText = extras.getCharSequence(android.app.Notification.EXTRA_BIG_TEXT)?.toString()
        val body = bigText ?: extras.getCharSequence(android.app.Notification.EXTRA_TEXT)?.toString().orEmpty()
        if (title.isBlank() && body.isBlank()) return

        val parsed = TransactionNotificationParser.parse(sbn.packageName, title, body) ?: return
        val signature = "${sbn.packageName}|${parsed.type}|${parsed.amount}|${parsed.title}"
        if (TransactionCaptureBridge.isDuplicate(signature)) return

        TransactionCaptureBridge.showConfirmationNotification(this, parsed)
    }
}
