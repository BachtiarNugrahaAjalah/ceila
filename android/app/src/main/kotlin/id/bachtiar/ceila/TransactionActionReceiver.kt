package id.bachtiar.ceila

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.widget.Toast
import org.json.JSONObject

class TransactionActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val notifId = intent.getIntExtra(TransactionCaptureBridge.EXTRA_NOTIF_ID, -1)
        if (notifId > 0) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(notifId)
        }

        when (intent.action) {
            TransactionCaptureBridge.ACTION_SAVE -> {
                val json = intent.getStringExtra(TransactionCaptureBridge.EXTRA_TX_JSON) ?: return
                TransactionCaptureBridge.enqueuePending(context, json)
                val summary = try {
                    val obj = JSONObject(json)
                    val amount = obj.optLong("amount", 0L)
                    val title = obj.optString("title", "Transaksi")
                    "Tersimpan: ${TransactionNotificationParser.formatRupiah(amount)} ($title)"
                } catch (_: Exception) {
                    "Transaksi disimpan ke Ceila"
                }
                Toast.makeText(context.applicationContext, summary, Toast.LENGTH_SHORT).show()
            }
            TransactionCaptureBridge.ACTION_DISMISS -> {
                // Notification already cancelled above.
            }
        }
    }
}
