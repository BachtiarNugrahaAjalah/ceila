package id.bachtiar.ceila

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.BaseAdapter
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.text.Collator
import kotlin.concurrent.thread

/**
 * The menu behind the floating icon: Ceila's own actions and shortcuts to other
 * apps. The user picks those apps in the same panel.
 */
class BubbleMenu(
    private val context: Context,
    private val windowManager: WindowManager,
    private val area: () -> BubbleArea,
    private val onQuickAdd: () -> Unit,
    private val onTurnOff: () -> Unit,
    private val onClosed: () -> Unit,
) {
    private class InstalledApp(val packageName: String, val label: String, val icon: Drawable)

    private val prefs = context.getSharedPreferences("ceila_bubble", Context.MODE_PRIVATE)
    private val main = Handler(Looper.getMainLooper())
    private var window: OverlayWindow? = null
    private var card: FrameLayout? = null
    private var picking = false

    val isOpen: Boolean get() = window != null

    fun open(): Boolean {
        if (isOpen) return true
        val area = area()
        val root = OverlayWindow(context) { if (picking) showGrid() else close() }.apply {
            setBackgroundColor(Color.parseColor("#66140A28"))
            setPadding(area.left, area.top, 0, 0)
            setOnClickListener { close() }
        }
        val panel = FrameLayout(context).apply {
            background = rounded(PANEL, 30)
            clipToOutline = true
            // Taps between the buttons must not close the menu.
            isClickable = true
        }
        val holder = FrameLayout(context)
        holder.addView(
            panel,
            FrameLayout.LayoutParams(
                minOf(dp(WIDTH_DP), area.right - area.left - dp(24)),
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER,
            ),
        )
        root.addView(
            holder,
            FrameLayout.LayoutParams(area.right - area.left, area.bottom - area.top),
        )
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT,
        ).apply { useWholeScreen() }
        card = panel
        showGrid()
        try {
            windowManager.addView(root, params)
        } catch (error: RuntimeException) {
            Log.w("CeilaBubble", "Menu window refused", error)
            card = null
            return false
        }
        window = root
        root.alpha = 0f
        root.animate().alpha(1f).setDuration(ANIMATION_MS).start()
        panel.scaleX = 0.85f
        panel.scaleY = 0.85f
        panel.animate().scaleX(1f).scaleY(1f).setDuration(ANIMATION_MS).start()
        return true
    }

    fun close() {
        val root = window ?: return
        window = null
        card = null
        picking = false
        if (root.isAttachedToWindow) windowManager.removeViewImmediate(root)
        onClosed()
    }

    private fun showGrid() {
        picking = false
        val apps = savedApps()
        val shortcuts = apps.packages.mapNotNull { name ->
            findApp(name)?.let { app ->
                cell(app.label, appIcon(app.icon), "Buka ${app.label}") { launch(name) }
                    .also { it.setOnLongClickListener { showPicker(); true } }
            }
        }.toMutableList()
        if (shortcuts.size < QuickAccessApps.MAX) {
            shortcuts += cell("Tambah", actionIcon(R.drawable.ic_menu_add, SLOT), "Tambah aplikasi") {
                showPicker()
            }
        }
        val content = column().apply {
            setPadding(dp(10), dp(16), dp(10), dp(12))
            addRows(
                listOf(
                    cell("Catat", actionIcon(R.drawable.ic_menu_add, ACCENT), "Catat cepat") {
                        close()
                        onQuickAdd()
                    },
                    cell("Buka Ceila", actionIcon(R.drawable.ic_ceila_mark, ACCENT)) {
                        launch(context.packageName)
                    },
                    cell("Matikan ikon", actionIcon(R.drawable.ic_menu_power, OFF), "Matikan floating icon") {
                        close()
                        onTurnOff()
                    },
                ),
            )
            addView(
                header("Akses cepat", if (apps.packages.isEmpty()) null else "Atur") { showPicker() },
            )
            addRows(shortcuts)
        }
        show(ScrollView(context).apply { addView(content) })
    }

    private fun showPicker() {
        picking = true
        val apps = savedApps()
        val list = ListView(context).apply {
            divider = null
            isFastScrollEnabled = true
        }
        val status = text("Memuat aplikasi...", 14f).apply {
            gravity = Gravity.CENTER
        }
        val content = column().apply {
            setPadding(dp(10), dp(8), dp(10), 0)
            addView(header("Pilih aplikasi (maks. ${QuickAccessApps.MAX})", "Selesai") { showGrid() })
            val height = area().let { minOf(dp(400), it.bottom - it.top - dp(110)) }
            addView(
                FrameLayout(context).apply {
                    addView(list)
                    addView(status)
                },
                LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, height),
            )
        }
        show(content)
        thread(name = "ceila-apps") {
            val installed = loadInstalledApps()
            main.post {
                if (!picking || content.parent == null) return@post
                // A removed app would keep its slot without being listed here.
                apps.retain(installed.map { it.packageName }.toSet())
                status.visibility = View.GONE
                list.adapter = AppAdapter(installed, apps)
                list.setOnItemClickListener { _, _, position, _ ->
                    if (apps.toggle(installed[position].packageName)) {
                        prefs.edit().putString(APPS_KEY, apps.save()).apply()
                        (list.adapter as BaseAdapter).notifyDataSetChanged()
                    } else {
                        toast("Sudah penuh. Hapus centang salah satu dulu.")
                    }
                }
            }
        }
    }

    private fun show(content: View) {
        val panel = card ?: return
        panel.removeAllViews()
        panel.addView(content)
    }

    private fun savedApps() = QuickAccessApps(prefs.getString(APPS_KEY, null))

    private fun launch(packageName: String) {
        val intent = context.packageManager.getLaunchIntentForPackage(packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            // Before closing: Android wants a visible window for this.
            if (intent != null) context.startActivity(intent) else toast("Aplikasi tidak bisa dibuka.")
        } catch (error: RuntimeException) {
            Log.w("CeilaBubble", "Launch refused", error)
            toast("Aplikasi tidak bisa dibuka.")
        }
        close()
    }

    /** Null if the app was uninstalled or disabled. */
    private fun findApp(packageName: String): InstalledApp? {
        val manager = context.packageManager
        val intent = manager.getLaunchIntentForPackage(packageName) ?: return null
        val info = manager.resolveActivity(intent, 0) ?: return null
        return InstalledApp(packageName, info.loadLabel(manager).toString(), info.loadIcon(manager))
    }

    private fun loadInstalledApps(): List<InstalledApp> {
        val manager = context.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val order = Collator.getInstance()
        return manager.queryIntentActivities(intent, 0)
            .distinctBy { it.activityInfo.packageName }
            .filter { it.activityInfo.packageName != context.packageName }
            .map {
                InstalledApp(
                    it.activityInfo.packageName,
                    it.loadLabel(manager).toString(),
                    // Full icons of a hundred apps would take too much memory.
                    shrink(it.loadIcon(manager), dp(36)),
                )
            }
            .sortedWith { a, b -> order.compare(a.label, b.label) }
    }

    private fun shrink(icon: Drawable, size: Int): Drawable {
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        icon.setBounds(0, 0, size, size)
        icon.draw(Canvas(bitmap))
        return BitmapDrawable(context.resources, bitmap)
    }

    private fun column() = LinearLayout(context).apply { orientation = LinearLayout.VERTICAL }

    private fun LinearLayout.addRows(cells: List<View>) {
        for (row in cells.chunked(COLUMNS)) {
            val line = LinearLayout(context)
            repeat(COLUMNS) { index ->
                line.addView(
                    row.getOrNull(index) ?: View(context),
                    LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
                )
            }
            addView(line)
        }
    }

    private fun cell(
        label: String,
        icon: ImageView,
        description: String = label,
        onClick: () -> Unit,
    ): View = column().apply {
        gravity = Gravity.CENTER_HORIZONTAL
        setPadding(dp(4), dp(10), dp(4), dp(10))
        background = pressable(null, 18)
        contentDescription = description
        setOnClickListener { onClick() }
        addView(icon, LinearLayout.LayoutParams(dp(ICON_DP), dp(ICON_DP)))
        addView(
            text(label, 12f).apply {
                gravity = Gravity.CENTER
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                setPadding(0, dp(6), 0, 0)
            },
        )
    }

    private fun actionIcon(drawable: Int, color: String) = ImageView(context).apply {
        setImageResource(drawable)
        scaleType = ImageView.ScaleType.FIT_CENTER
        setPadding(dp(13), dp(13), dp(13), dp(13))
        background = rounded(color, 17)
    }

    private fun appIcon(icon: Drawable) = ImageView(context).apply {
        setImageDrawable(icon)
        setPadding(dp(2), dp(2), dp(2), dp(2))
    }

    private fun header(title: String, action: String?, onClick: () -> Unit) =
        LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(48)
            setPadding(dp(10), 0, 0, 0)
            addView(
                text(title, 13f).apply {
                    setTextColor(Color.parseColor(MUTED))
                    setTypeface(typeface, Typeface.BOLD)
                },
                LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
            )
            if (action != null) {
                addView(
                    text(action, 14f).apply {
                        gravity = Gravity.CENTER
                        minHeight = dp(48)
                        minWidth = dp(64)
                        setPadding(dp(12), 0, dp(12), 0)
                        setTextColor(Color.parseColor(LINK))
                        setTypeface(typeface, Typeface.BOLD)
                        background = pressable(null, 16)
                        setOnClickListener { onClick() }
                    },
                )
            }
        }

    private fun text(value: String, size: Float) = TextView(context).apply {
        text = value
        textSize = size
        setTextColor(Color.WHITE)
    }

    private fun rounded(color: String, radius: Int) = GradientDrawable().apply {
        setColor(Color.parseColor(color))
        cornerRadius = dp(radius).toFloat()
    }

    private fun pressable(content: Drawable?, radius: Int) = RippleDrawable(
        ColorStateList.valueOf(Color.parseColor("#33FFFFFF")),
        content,
        rounded("#FFFFFF", radius),
    )

    private fun toast(message: String) =
        Toast.makeText(context.applicationContext, message, Toast.LENGTH_SHORT).show()

    private fun dp(value: Int): Int = (value * context.resources.displayMetrics.density).toInt()

    private inner class AppAdapter(
        private val installed: List<InstalledApp>,
        private val apps: QuickAccessApps,
    ) : BaseAdapter() {
        override fun getCount() = installed.size
        override fun getItem(position: Int) = installed[position]
        override fun getItemId(position: Int) = position.toLong()

        @SuppressLint("SetTextI18n")
        override fun getView(position: Int, recycled: View?, parent: ViewGroup): View {
            val row = recycled as? LinearLayout ?: LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL
                minimumHeight = dp(56)
                setPadding(dp(10), 0, dp(10), 0)
                addView(ImageView(context), LinearLayout.LayoutParams(dp(36), dp(36)))
                addView(
                    text("", 15f).apply {
                        maxLines = 1
                        ellipsize = TextUtils.TruncateAt.END
                        setPadding(dp(14), 0, dp(8), 0)
                    },
                    LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f),
                )
                addView(
                    CheckBox(context).apply {
                        buttonTintList = ColorStateList.valueOf(Color.parseColor(LINK))
                        // The whole row is the button.
                        isClickable = false
                        isFocusable = false
                    },
                )
            }
            val app = installed[position]
            (row.getChildAt(0) as ImageView).setImageDrawable(app.icon)
            (row.getChildAt(1) as TextView).text = app.label
            (row.getChildAt(2) as CheckBox).isChecked = app.packageName in apps
            return row
        }
    }

    private companion object {
        const val APPS_KEY = "quick_access_apps"
        const val COLUMNS = 3
        const val WIDTH_DP = 312
        const val ICON_DP = 52
        const val ANIMATION_MS = 140L
        const val PANEL = "#F2221539"
        const val ACCENT = "#6233C4"
        const val OFF = "#B3203F"
        const val SLOT = "#3D2C61"
        const val MUTED = "#C9BCE6"
        const val LINK = "#D3C4F2"
    }
}
