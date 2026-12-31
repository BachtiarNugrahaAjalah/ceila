package id.bachtiar.ceila

import org.junit.Assert.assertEquals
import org.junit.Test

class PaymentSessionTrackerTest {
    private val dana = "id.dana"
    private val home = "launcher"
    private val tracker = PaymentSessionTracker(setOf(dana, "ovo.id"), "ceila")

    private fun due(now: Long) = tracker.takeDue(now)

    @Test
    fun remindsOnceAfterAVisit() {
        tracker.onForeground(dana, 0)
        assertEquals(emptyList<PaymentVisit>(), due(20_000))
        tracker.onForeground(home, 20_000)
        assertEquals(emptyList<PaymentVisit>(), due(25_000))
        assertEquals(listOf(PaymentVisit(dana, 20_000)), due(30_000))
        assertEquals(emptyList<PaymentVisit>(), due(35_000))
    }

    @Test
    fun ignoresShortVisitsAndOtherApps() {
        tracker.onForeground(dana, 0)
        tracker.onForeground("chat", 4_999)
        tracker.onForeground(home, 90_000)
        assertEquals(emptyList<PaymentVisit>(), due(120_000))
    }

    @Test
    fun remindsAfterFiveSeconds() {
        tracker.onForeground(dana, 0)
        tracker.onForeground(home, 5_000)
        assertEquals(listOf(PaymentVisit(dana, 5_000)), due(15_000))
    }

    @Test
    fun staysQuietWhenTheAppSentANotification() {
        tracker.onForeground(dana, 0)
        tracker.onTransaction(dana)
        // Another screen of the same app is still the same visit.
        tracker.onForeground(dana, 10_000)
        tracker.onForeground(home, 40_000)
        assertEquals(emptyList<PaymentVisit>(), due(60_000))
    }

    @Test
    fun countsAQuickDetourAsOneVisit() {
        tracker.onForeground(dana, 0)
        tracker.onForeground("sms", 3_000)
        tracker.onForeground(dana, 8_000)
        tracker.onForeground(home, 11_000)
        assertEquals(listOf(PaymentVisit(dana, 11_000)), due(21_000))
    }

    @Test
    fun opensCeilaMeansNoReminder() {
        tracker.onForeground(dana, 0)
        tracker.onForeground("ceila", 20_000)
        assertEquals(emptyList<PaymentVisit>(), due(40_000))
    }

    @Test
    fun remindsAfterUnlockingUnlessItIsTooLate() {
        tracker.onForeground(dana, 0)
        tracker.onScreenOff(20_000)
        assertEquals(listOf(PaymentVisit(dana, 20_000)), due(120_000))
        tracker.onForeground(dana, 200_000)
        tracker.onScreenOff(220_000)
        assertEquals(emptyList<PaymentVisit>(), due(220_000 + 3_600_000))
    }
}
