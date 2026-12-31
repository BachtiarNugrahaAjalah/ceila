package id.bachtiar.ceila

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView

/** The small card next to the floating icon: a question and two answers. */
@SuppressLint("ViewConstructor")
class BubbleMessage(
    context: Context,
    question: String,
    onYes: () -> Unit,
    onNo: () -> Unit,
) : LinearLayout(context) {
    private val dark = resources.configuration.uiMode and
        Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    init {
        orientation = VERTICAL
        setPadding(dp(16), dp(14), dp(16), dp(10))
        background = rounded(if (dark) "#2A2140" else "#FFFFFF", 18).apply {
            setStroke(dp(1), Color.parseColor(if (dark) "#4A3B70" else "#E0D6F5"))
        }
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        addView(
            TextView(context).apply {
                text = question
                textSize = 15f
                maxWidth = dp(210)
                setTypeface(typeface, Typeface.BOLD)
                setTextColor(Color.parseColor(if (dark) "#F3EEFF" else "#24173F"))
            },
        )
        addView(
            LinearLayout(context).apply {
                gravity = Gravity.END
                addView(button("Tidak", if (dark) "#CDB9FF" else "#6233C4", null, onNo))
                addView(button("Catat", "#FFFFFF", "#6233C4", onYes))
            },
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(8)
            },
        )
    }

    private fun button(label: String, color: String, fill: String?, onClick: () -> Unit) =
        TextView(context).apply {
            text = label
            textSize = 14f
            gravity = Gravity.CENTER
            minHeight = dp(48)
            minWidth = dp(72)
            setPadding(dp(16), 0, dp(16), 0)
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.parseColor(color))
            fill?.let { background = rounded(it, 24) }
            setOnClickListener { onClick() }
        }

    private fun rounded(color: String, radius: Int) = GradientDrawable().apply {
        setColor(Color.parseColor(color))
        cornerRadius = dp(radius).toFloat()
    }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
