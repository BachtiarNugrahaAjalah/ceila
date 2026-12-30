package id.bachtiar.ceila

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Log

/** Brings the floating icon back after a reboot or an app update. */
class BubbleBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            return
        }
        if (!BubbleService.isEnabled(context) || !Settings.canDrawOverlays(context)) return
        try {
            BubbleService.start(context)
        } catch (error: IllegalStateException) {
            Log.w("CeilaBubble", "Start after boot refused", error)
        }
    }
}
