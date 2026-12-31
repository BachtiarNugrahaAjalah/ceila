package id.bachtiar.ceila

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import org.json.JSONObject

/** Asks whether a payment should be written down. */
object PaymentReminder {
    private const val CHANNEL_ID = "ceila_payment_reminder"
    private const val FIRST_NOTIFICATION_ID = 4700
    private const val TIMEOUT_MS = 60 * 60_000L

    /** Beside the floating icon when it is on screen, else as a notification. */
    fun show(context: Context, visit: PaymentVisit) {
        val app = TransactionNotificationParser.supportedPackages[visit.packageName] ?: return
        if (BubbleService.showPaymentMessage(visit.packageName, app)) return
        notify(context, visit, app)
    }

    /** The transaction notification came after all. */
    fun cancel(context: Context, packageName: String) {
        BubbleService.hidePaymentMessage(packageName)
        context.getSystemService(NotificationManager::class.java)
            .cancel(notificationId(packageName))
    }

    fun question(app: String) = "Barusan bayar pakai $app?"

    fun entryTitle(app: String) = "Pembayaran $app"

    private fun notificationId(packageName: String): Int =
        FIRST_NOTIFICATION_ID +
            TransactionNotificationParser.supportedPackages.keys.indexOf(packageName)

    private fun notify(context: Context, visit: PaymentVisit, app: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Pengingat setelah bayar",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Muncul setelah memakai aplikasi bank atau e-wallet yang tidak mengirim notifikasi transaksi"
            },
        )
        val id = notificationId(visit.packageName)
        // No amount: the form opens with that field still empty.
        val draft = JSONObject().apply {
            put("type", "expense")
            put("title", entryTitle(app))
            put("createdAt", visit.leftAt)
        }.toString()
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            context,
            id,
            Intent(context, MainActivity::class.java).apply {
                this.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra(TransactionCaptureBridge.EXTRA_OPEN_DRAFT, true)
                putExtra(TransactionCaptureBridge.EXTRA_TX_JSON, draft)
                putExtra(TransactionCaptureBridge.EXTRA_NOTIF_ID, id)
            },
            flags,
        )
        val dismiss = PendingIntent.getBroadcast(
            context,
            id,
            Intent(context, TransactionActionReceiver::class.java).apply {
                action = TransactionCaptureBridge.ACTION_DISMISS
                putExtra(TransactionCaptureBridge.EXTRA_NOTIF_ID, id)
            },
            flags,
        )
        manager.notify(
            id,
            NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_ceila_mark)
                .setContentTitle(question(app))
                .setContentText("Ketuk untuk mencatat nominalnya.")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setTimeoutAfter(TIMEOUT_MS)
                .setContentIntent(open)
                .addAction(0, "Catat", open)
                .addAction(0, "Tidak", dismiss)
                .build(),
        )
    }
}
