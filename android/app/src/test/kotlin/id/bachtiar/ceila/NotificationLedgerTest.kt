package id.bachtiar.ceila

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NotificationLedgerTest {
    private val text = "Pembayaran Rp 10.000 berhasil"

    @Test
    fun twoEqualPaymentsWithinAMinuteAreBothNew() {
        val ledger = NotificationLedger(null, 0)
        assertTrue(ledger.accept("id.dana", "a", 1_000, text))
        assertTrue(ledger.accept("id.dana", "b", 31_000, text))
        // Some apps reuse one notification id for every payment.
        assertTrue(ledger.accept("id.dana", "b", 61_000, text))
    }

    @Test
    fun onePaymentAnnouncedTwiceIsAskedOnce() {
        val ledger = NotificationLedger(null, 0)
        assertTrue(ledger.accept("id.dana", "a", 1_000, text))
        assertFalse(ledger.accept("id.dana", "b", 2_000, text))
        assertTrue(ledger.accept("ovo.id", "c", 2_000, text))
    }

    @Test
    fun remembersReadNotificationsAfterARestart() {
        val before = NotificationLedger(null, 0)
        before.accept("id.dana", "a", 1_000, text)
        val after = NotificationLedger(before.save(), 90_000)
        assertFalse(after.accept("id.dana", "a", 1_000, text))
        // Arrived while the listener was cut off.
        assertTrue(after.accept("id.dana", "b", 50_000, text))
    }

    @Test
    fun leavesNotificationsFromBeforeTheFirstRunAlone() {
        assertFalse(NotificationLedger(null, 5_000).accept("id.dana", "a", 4_000, text))
    }
}
