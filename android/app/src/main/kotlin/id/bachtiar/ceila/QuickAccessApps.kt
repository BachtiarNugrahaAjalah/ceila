package id.bachtiar.ceila

/** The apps the user put in the floating menu, in the order they were added. */
class QuickAccessApps(saved: String?) {
    private val chosen = saved.orEmpty().lines()
        .filter { it.isNotBlank() }
        .distinct()
        .take(MAX)
        .toMutableList()

    val packages: List<String> get() = chosen.toList()

    operator fun contains(packageName: String): Boolean = packageName in chosen

    /** Adds or removes an app; returns false if every slot is taken. */
    fun toggle(packageName: String): Boolean {
        if (chosen.remove(packageName)) return true
        if (chosen.size >= MAX) return false
        chosen += packageName
        return true
    }

    /** Frees the slots of apps that are no longer installed. */
    fun retain(installed: Set<String>) {
        chosen.retainAll(installed)
    }

    fun save(): String = chosen.joinToString("\n")

    companion object {
        const val MAX = 6
    }
}
