package id.bachtiar.ceila

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class QuickAccessAppsTest {
    @Test
    fun keepsTheOrderAfterSaving() {
        val apps = QuickAccessApps(null)
        apps.toggle("b")
        apps.toggle("a")
        assertEquals(listOf("b", "a"), QuickAccessApps(apps.save()).packages)
        apps.toggle("b")
        assertEquals(listOf("a"), QuickAccessApps(apps.save()).packages)
    }

    @Test
    fun hasSixSlots() {
        val apps = QuickAccessApps(null)
        repeat(6) { assertTrue(apps.toggle("app$it")) }
        assertFalse(apps.toggle("app6"))
        assertFalse("app6" in apps)
        // Removing one makes room again.
        assertTrue(apps.toggle("app0"))
        assertTrue(apps.toggle("app6"))
    }

    @Test
    fun uninstalledAppsFreeTheirSlot() {
        val apps = QuickAccessApps("a\nb\nc")
        apps.retain(setOf("a", "c", "d"))
        assertEquals(listOf("a", "c"), apps.packages)
    }
}
