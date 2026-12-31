package id.bachtiar.ceila

/**
 * Remembers which notifications were already read.
 *
 * It lets the listener look again at everything in the shade after Android
 * reconnects it, without asking about the same payment twice. Only hashes are
 * kept, never the text.
 */
class NotificationLedger(saved: String?, now: Long) {
    private data class Seen(val postedAt: Long, val id: Int, val text: Int)

    /** Older notifications predate the ledger, so nothing is known about them. */
    private val since: Long
    private val seen = ArrayDeque<Seen>()

    init {
        val lines = saved.orEmpty().lines().filter { it.isNotBlank() }
        since = lines.firstOrNull()?.toLongOrNull() ?: now
        for (line in lines.drop(1)) {
            val parts = line.split(':')
            if (parts.size != 3) continue
            seen += Seen(
                parts[0].toLongOrNull() ?: continue,
                parts[1].toIntOrNull() ?: continue,
                parts[2].toIntOrNull() ?: continue,
            )
        }
    }

    /**
     * Records a notification and tells whether it is a new one.
     *
     * The same text again within [REPEAT_MS] is one payment announced twice.
     * After that it counts as another payment of the same amount.
     */
    fun accept(app: String, key: String, postedAt: Long, text: String): Boolean {
        if (postedAt < since) return false
        val id = key.hashCode()
        val textHash = "$app|$text".hashCode()
        val known = seen.any {
            (it.id == id && it.postedAt == postedAt) ||
                (it.text == textHash && kotlin.math.abs(it.postedAt - postedAt) < REPEAT_MS)
        }
        if (known) return false
        seen += Seen(postedAt, id, textHash)
        while (seen.size > MAX_SEEN) seen.removeFirst()
        return true
    }

    fun save(): String =
        (listOf("$since") + seen.map { "${it.postedAt}:${it.id}:${it.text}" }).joinToString("\n")

    companion object {
        const val REPEAT_MS = 10_000L
        private const val MAX_SEEN = 300
    }
}
