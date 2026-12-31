package id.bachtiar.ceila

import java.util.Locale

data class ParsedTransaction(
    val type: String, // "expense" or "income"
    val amount: Long,
    val title: String,
    val category: String,
    val sourceApp: String,
    val note: String,
)

object TransactionNotificationParser {
    val supportedPackages: Map<String, String> = mapOf(
        "com.bca" to "BCA mobile",
        "com.bca.mybca.omni.android" to "myBCA",
        "com.bcadigital.blu" to "blu",
        "id.co.bri.brimo" to "BRImo",
        "id.bmri.livin" to "Livin' Mandiri",
        "id.bni.wondr" to "wondr BNI",
        "src.com.bni" to "BNI Mobile",
        "id.co.bankbkemobile.digitalbank" to "SeaBank",
        "com.jago.digitalBanking" to "Bank Jago",
        "com.bsm.activity2" to "BSI Mobile",
        "id.co.bankbsi.byond" to "BYOND BSI",
        "id.co.cimbniaga.mobile.android" to "OCTO Mobile",
        "net.myinfosys.PermataMobileX" to "Permata ME",
        "com.btpn.dc" to "Jenius",
        "id.superbank.app" to "Superbank",
        "com.allo.bank" to "Allo Bank",
        "id.co.bjj.banksaqu" to "Bank Saqu",
        "com.bnc.finance" to "neobank",
        "id.krom.bank" to "Krom",
        "com.gojek.gopay" to "GoPay",
        "com.gojek.app" to "Gojek",
        "ovo.id" to "OVO",
        "id.dana" to "DANA",
        "com.shopee.id" to "Shopee",
        "com.shopeepay.id" to "ShopeePay",
        "com.telkom.mwallet" to "LinkAja",
        "id.flip" to "Flip",
    )

    /** Gojek and Shopee are left out: most visits there are not payments. */
    val paymentPackages: Set<String> =
        supportedPackages.keys - setOf("com.gojek.app", "com.shopee.id")

    private val failureKeywords = listOf("gagal", "ditolak", "dibatalkan")

    private val securityRegex = Regex(
        """\botp\b|kode verifikasi|kode rahasia|jangan berikan|jangan bagikan|""" +
            """\blogin\b|masuk akun|verifikasi|reset pin|ubah pin""",
    )

    private val promoRegex = Regex(
        """promo|diskon|voucher|cashback hingga|cashback s/d|menangkan|undian|""" +
            """kadaluarsa|kedaluwarsa""",
    )

    /** Conditions of an offer, not a payment that already happened. */
    private val offerRegex = Regex(
        """\b(min|minimal|minimum|hingga|s/d|cuma|hanya|setiap|yuk|buruan|klaim)\b""",
    )

    private val completedRegex = Regex(
        """\b(pembayaran|transaksi|transfer|pembelian|pengiriman|penarikan|top ?up|""" +
            """isi saldo|qris|bayar|kirim|payment|refund)\b.*\b(berhasil|sukses|successful|diterima)\b|""" +
            """\b(berhasil|sukses|telah)\s+(di)?(bayar|transfer|kirim|terima|debit|kredit)|""" +
            """\b(didebit|dikreditkan)\b|\b(uang|dana|transfer|saldo) masuk\b""",
    )

    /** Ends a clause, but not inside "Rp25.000,00". */
    private val clauseEnd = Regex("""(?<=[.,!?;])\s+""")

    private val incomeKeywords = listOf(
        "uang masuk",
        "dana masuk",
        "transfer masuk",
        "saldo masuk",
        "saldo bertambah",
        "saldo dana bertambah",
        "berhasil diterima",
        "telah diterima",
        "berhasil terima",
        "menerima dana",
        "menerima transfer",
        "menerima rp",
        "menerima idr",
        "terima dana",
        "terima transfer",
        "terima rp",
        "isi saldo",
        "top up berhasil",
        "dana kaget",
        "dikreditkan",
        "kredit",
        "credited",
        "received",
        "incoming transfer",
        "cashback diterima",
        "refund berhasil",
    )

    private val expenseKeywords = listOf(
        "pembayaran",
        "berhasil dibayar",
        "berhasil bayar",
        "dibayar",
        "bayar",
        "transaksi berhasil",
        "transfer berhasil",
        "transfer ke",
        "kirim uang",
        "kirim dana",
        "uang keluar",
        "dana keluar",
        "pembelian",
        "didebit",
        "debit",
        "debited",
        "qris",
        "belanja",
        "tagihan",
        "tarik tunai",
        "payment",
        "paid",
        "sent",
    )

    private val amountRegex = Regex(
        """(?:rp\.?|idr)\s*([0-9][0-9.,]*)""",
        RegexOption.IGNORE_CASE,
    )

    private val merchantRegex = Regex(
        """(?:\bdi\b|\bke\b|\bdari\b|\bmerchant\b|\bpenerima\b)\s+([A-Za-z0-9&'().,/\- ]{2,45})""",
        RegexOption.IGNORE_CASE,
    )

    fun parse(packageName: String, title: String, text: String): ParsedTransaction? {
        val sourceApp = supportedPackages[packageName] ?: return null
        return parseWithSource(sourceApp, title, text)
    }

    fun parseWithSource(sourceApp: String, title: String, text: String): ParsedTransaction? {
        val combined = "$title $text".trim().replace(Regex("\\s+"), " ")
        if (combined.isEmpty()) return null
        val payment = withoutNoise(combined) ?: return null
        val lower = payment.lowercase(Locale.ROOT)

        val amount = extractAmount(payment) ?: return null
        if (amount <= 0L) return null

        // "kredit" means money in, except in "kartu kredit".
        val withoutCreditCard = lower.replace("kartu kredit", "kartu")
        val isIncome = incomeKeywords.any { withoutCreditCard.contains(it) }
        val isExpense = expenseKeywords.any { lower.contains(it) }
        if (!isIncome && !isExpense) return null

        // Income takes priority when explicit incoming phrases appear (e.g. "Transfer masuk ... berhasil").
        val type = if (isIncome) "income" else "expense"
        val parsedTitle = extractTitle(sourceApp, type, payment)
        val category = guessCategory(type, lower)
        val snippet = combined.take(140)
        val note = "Sumber: $sourceApp • $snippet"

        return ParsedTransaction(
            type = type,
            amount = amount,
            title = parsedTitle,
            category = category,
            sourceApp = sourceApp,
            note = note,
        )
    }

    /**
     * Drops advertising and security advice that apps attach to a payment.
     *
     * Returns null if what remains is not clearly a finished payment.
     */
    private fun withoutNoise(text: String): String? {
        val lower = text.lowercase(Locale.ROOT)
        if (failureKeywords.any { lower.contains(it) }) return null
        if (!promoRegex.containsMatchIn(lower) && !securityRegex.containsMatchIn(lower)) {
            return text
        }
        val kept = text.split(clauseEnd).filter { clause ->
            val part = clause.lowercase(Locale.ROOT)
            !securityRegex.containsMatchIn(part) &&
                (!promoRegex.containsMatchIn(part) || completedRegex.containsMatchIn(part))
        }.joinToString(" ")
        val keptLower = kept.lowercase(Locale.ROOT)
        return kept.takeIf {
            completedRegex.containsMatchIn(keptLower) && !offerRegex.containsMatchIn(keptLower)
        }
    }

    fun extractAmount(text: String): Long? {
        val match = amountRegex.find(text) ?: return null
        var raw = match.groupValues[1].trim()
        // Strip trailing punctuation (e.g. "Rp25.000.")
        raw = raw.trimEnd('.', ',')
        // Strip Indonesian/English decimal cents (",00" or ".00" at the end)
        if (raw.matches(Regex(""".*[.,]\d{2}$"""))) {
            val sepIndex = raw.length - 3
            val beforeSep = raw.substring(0, sepIndex)
            val sep = raw[sepIndex]
            // Only treat as decimal cents if there is another separator before it
            // or if the separator is a comma (standard Indonesian decimal).
            if (sep == ',' || beforeSep.contains(',')) {
                raw = beforeSep
            }
        }
        val digits = raw.replace(".", "").replace(",", "")
        return digits.toLongOrNull()
    }

    private fun extractTitle(sourceApp: String, type: String, combined: String): String {
        val merchantMatch = merchantRegex.find(combined)
        if (merchantMatch != null) {
            var candidate = merchantMatch.groupValues[1].trim()
            candidate = candidate
                .replace(Regex("""\b(berhasil|sukses|pada|tanggal|sebesar|dengan|rp\.?|idr).*$""", RegexOption.IGNORE_CASE), "")
                .trim(' ', '.', ',', '-', ':', '!')
            if (candidate.length >= 2) {
                val prefix = if (type == "income") "Terima dari " else ""
                return "$prefix$candidate".take(120)
            }
        }
        return if (type == "income") {
            "Pemasukan $sourceApp"
        } else {
            "Transaksi $sourceApp"
        }
    }

    /** Short words such as "ban" or "tol" also appear inside "bank" and "total". */
    private fun mentions(lower: String, word: String): Boolean =
        if (word.length <= 3) {
            Regex("\\b" + Regex.escape(word) + "\\b").containsMatchIn(lower)
        } else {
            lower.contains(word)
        }

    private fun guessCategory(type: String, lower: String): String {
        if (type == "income") {
            return when {
                lower.contains("gaji") || lower.contains("payroll") -> "Gaji"
                lower.contains("bonus") || lower.contains("cashback") -> "Bonus"
                else -> "Lainnya"
            }
        }
        return when {
            listOf("kopi", "coffee", "cafe", "resto", "warung", "makan", "food", "gofood", "grabfood", "shopeefood", "bakso", "mie", "ayam", "kfc", "mcd", "starbucks", "mixue", "kenangan").any { mentions(lower, it) } -> "Makan"
            listOf("grab", "gojek", "goride", "gocar", "bluebird", "bensin", "spbu", "pertamina", "shell", "parkir", "tol", "kai", "kereta", "tiket", "transjakarta").any { mentions(lower, it) } -> "Transportasi"
            listOf("pln", "listrik", "pdam", "wifi", "indihome", "telkom", "pulsa", "paket data", "bpjs", "tagihan", "pajak", "pbb", "biznet").any { mentions(lower, it) } -> "Tagihan"
            listOf("bengkel", "servis", "oli", "ahass", "planet ban", "ban", "cuci motor", "cuci mobil").any { mentions(lower, it) } -> "Servis"
            listOf("tokopedia", "shopee", "lazada", "blibli", "indomaret", "alfamart", "alfamidi", "superindo", "hypermart", "belanja", "mart").any { mentions(lower, it) } -> "Belanja"
            else -> "Lainnya"
        }
    }

    fun formatRupiah(amount: Long): String {
        val digits = amount.toString()
        val sb = StringBuilder("Rp ")
        for (i in digits.indices) {
            val remaining = digits.length - i
            if (i > 0 && remaining % 3 == 0) {
                sb.append('.')
            }
            sb.append(digits[i])
        }
        return sb.toString()
    }
}
