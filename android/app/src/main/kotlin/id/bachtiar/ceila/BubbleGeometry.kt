package id.bachtiar.ceila

import kotlin.math.roundToInt

/** Part of the screen the bubble may rest in, in pixels. */
data class BubbleArea(val left: Int, val top: Int, val right: Int, val bottom: Int)

/** Resting place that survives rotation: a side and a relative height. */
data class BubbleDock(val left: Boolean, val heightFraction: Float)

object BubbleGeometry {
    fun dock(x: Int, y: Int, size: Int, area: BubbleArea): BubbleDock {
        val travel = (area.bottom - area.top - size).coerceAtLeast(1)
        return BubbleDock(
            left = x + size / 2 <= (area.left + area.right) / 2,
            heightFraction = ((y - area.top).toFloat() / travel).coerceIn(0f, 1f),
        )
    }

    fun position(
        dock: BubbleDock,
        size: Int,
        area: BubbleArea,
        tucked: Boolean = false,
    ): Pair<Int, Int> {
        // Only a quarter hides while idle, so one tap can still hit it outside
        // the strip where Android listens for the back gesture.
        val hidden = if (tucked) size / 4 else 0
        val x = if (dock.left) area.left - hidden else area.right - size + hidden
        val travel = (area.bottom - area.top - size).coerceAtLeast(0)
        return x to area.top + (travel * dock.heightFraction).roundToInt()
    }

    /** Puts a message beside the bubble, inside [area]. */
    fun messagePosition(
        bubble: Pair<Int, Int>,
        size: Int,
        left: Boolean,
        width: Int,
        height: Int,
        area: BubbleArea,
    ): Pair<Int, Int> {
        val x = if (left) bubble.first + size else bubble.first - width
        val y = bubble.second + (size - height) / 2
        return x.coerceIn(area.left, (area.right - width).coerceAtLeast(area.left)) to
            y.coerceIn(area.top, (area.bottom - height).coerceAtLeast(area.top))
    }

    fun isOnTarget(centerX: Int, centerY: Int, target: Pair<Int, Int>, radius: Int): Boolean {
        val dx = (centerX - target.first).toLong()
        val dy = (centerY - target.second).toLong()
        return dx * dx + dy * dy <= radius.toLong() * radius
    }
}
