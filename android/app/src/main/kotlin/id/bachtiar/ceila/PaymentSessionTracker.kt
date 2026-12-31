package id.bachtiar.ceila

/** A finished visit to a payment app without a transaction notification. */
data class PaymentVisit(val packageName: String, val leftAt: Long)

/**
 * Decides after which visits to a payment app a reminder is useful.
 *
 * Works on times only, so it does not depend on Android.
 */
class PaymentSessionTracker(
    private val watched: Set<String>,
    private val ownPackage: String,
) {
    private class Session {
        var resumedAt: Long? = null
        var foregroundMs = 0L
        var leftAt = 0L
        var recorded = false
    }

    private val sessions = LinkedHashMap<String, Session>()

    fun onForeground(packageName: String, time: Long) {
        if (sessions[packageName]?.resumedAt != null) return
        leaveCurrent(time)
        if (packageName == ownPackage) {
            // The user is probably writing it down already.
            sessions.clear()
            return
        }
        if (packageName !in watched) return
        val old = sessions[packageName]
        val session = if (old == null || time - old.leftAt >= SETTLE_MS) Session() else old
        session.resumedAt = time
        sessions[packageName] = session
    }

    fun onScreenOff(time: Long) = leaveCurrent(time)

    /** The app did send a notification, so there is nothing to remind about. */
    fun onTransaction(packageName: String) {
        sessions[packageName]?.recorded = true
    }

    /** Returns finished visits once; call it regularly. */
    fun takeDue(now: Long): List<PaymentVisit> {
        val finished = sessions.filterValues {
            it.resumedAt == null && now - it.leftAt >= SETTLE_MS
        }
        sessions.keys.removeAll(finished.keys)
        return finished
            .filterValues {
                !it.recorded && it.foregroundMs >= MIN_VISIT_MS && now - it.leftAt <= STALE_MS
            }
            .map { (app, session) -> PaymentVisit(app, session.leftAt) }
    }

    fun clear() = sessions.clear()

    private fun leaveCurrent(time: Long) {
        for (session in sessions.values) {
            val resumedAt = session.resumedAt ?: continue
            session.foregroundMs += (time - resumedAt).coerceAtLeast(0)
            session.resumedAt = null
            session.leftAt = time
        }
    }

    companion object {
        /** Only skips apps opened by accident; a quick payment must still count. */
        const val MIN_VISIT_MS = 5_000L

        /** Time for a late notification, or for coming back from another app. */
        const val SETTLE_MS = 10_000L

        /** After this the question would only be confusing. */
        const val STALE_MS = 15 * 60_000L
    }
}
