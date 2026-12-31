package id.bachtiar.ceila

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BubbleGeometryTest {
    private val portrait = BubbleArea(left = 0, top = 60, right = 1080, bottom = 2340)
    private val landscape = BubbleArea(left = 100, top = 60, right = 2340, bottom = 1020)
    private val size = 160

    @Test
    fun `snaps to the nearest side`() {
        assertTrue(BubbleGeometry.dock(300, 900, size, portrait).left)
        assertFalse(BubbleGeometry.dock(600, 900, size, portrait).left)
    }

    @Test
    fun `stays inside the area when dropped outside it`() {
        val low = BubbleGeometry.dock(0, 9000, size, portrait)
        assertEquals(2340 - size, BubbleGeometry.position(low, size, portrait).second)
        val high = BubbleGeometry.dock(0, -500, size, portrait)
        assertEquals(60, BubbleGeometry.position(high, size, portrait).second)
    }

    @Test
    fun `keeps its side and relative height after rotation`() {
        val dock = BubbleGeometry.dock(1000, 1120, size, portrait)
        val (x, y) = BubbleGeometry.position(dock, size, landscape)
        assertEquals(2340 - size, x)
        assertEquals(460, y)
    }

    @Test
    fun `peeks out while idle but keeps most of itself on screen`() {
        val left = BubbleGeometry.position(BubbleDock(true, 0f), size, portrait, tucked = true)
        val right = BubbleGeometry.position(BubbleDock(false, 0f), size, portrait, tucked = true)
        assertEquals(-size / 4, left.first)
        assertEquals(1080 - size + size / 4, right.first)
    }

    @Test
    fun `is dismissed only on the target, not anywhere low on the screen`() {
        val target = 540 to 2200
        assertTrue(BubbleGeometry.isOnTarget(560, 2180, target, radius = 180))
        assertFalse(BubbleGeometry.isOnTarget(1000, 2200, target, radius = 180))
    }

    @Test
    fun messageSitsBesideTheBubbleAndStaysOnScreen() {
        val area = BubbleArea(0, 100, 1000, 2000)
        assertEquals(
            500 to 950,
            BubbleGeometry.messagePosition(900 to 900, 100, false, 400, 0, area),
        )
        assertEquals(
            100 to 100,
            BubbleGeometry.messagePosition(0 to 100, 100, true, 400, 300, area),
        )
        assertEquals(
            500 to 1700,
            BubbleGeometry.messagePosition(900 to 1900, 100, false, 400, 300, area),
        )
    }
}
