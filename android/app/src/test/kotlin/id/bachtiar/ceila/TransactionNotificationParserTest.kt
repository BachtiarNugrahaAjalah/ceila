package id.bachtiar.ceila

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TransactionNotificationParserTest {
    private fun parse(text: String, title: String = "Info") =
        TransactionNotificationParser.parseWithSource("BCA mobile", title, text)

    @Test
    fun readsExpense() {
        val tx = parse("Pembayaran QRIS Rp 25.000 di KOPI KENANGAN berhasil")!!
        assertEquals("expense", tx.type)
        assertEquals(25_000L, tx.amount)
        assertEquals("KOPI KENANGAN", tx.title)
        assertEquals("Makan", tx.category)
    }

    @Test
    fun readsIncome() {
        val tx = parse("Transfer masuk Rp1.500.000,00 dari BUDI")!!
        assertEquals("income", tx.type)
        assertEquals(1_500_000L, tx.amount)
        assertEquals("Terima dari BUDI", tx.title)
    }

    @Test
    fun readsAmountFormats() {
        assertEquals(25_000L, TransactionNotificationParser.extractAmount("Rp25.000."))
        assertEquals(25_000L, TransactionNotificationParser.extractAmount("IDR 25,000.00"))
        assertEquals(1_500_000L, TransactionNotificationParser.extractAmount("Rp 1.500.000,00"))
        assertNull(TransactionNotificationParser.extractAmount("25000"))
    }

    @Test
    fun ignoresOtpPromoAndFailedPayments() {
        assertNull(parse("Kode OTP 123456 untuk pembayaran Rp 25.000"))
        assertNull(parse("Promo! Bayar cuma Rp 1.000"))
        assertNull(parse("Pembayaran Rp 25.000 gagal"))
    }

    @Test
    fun ignoresUnknownApps() {
        assertNull(TransactionNotificationParser.parse("com.contoh", "Info", "Pembayaran Rp 25.000 berhasil"))
    }

    @Test
    fun creditCardPaymentIsAnExpense() {
        assertEquals("expense", parse("Pembayaran kartu kredit Rp 500.000 berhasil")!!.type)
    }

    @Test
    fun shortCategoryWordsMustMatchWholeWords() {
        assertEquals("Lainnya", parse("Transfer ke Bank Jago Rp 50.000 berhasil")!!.category)
        assertEquals("Lainnya", parse("Total pembayaran Rp 50.000 berhasil")!!.category)
        assertEquals("Servis", parse("Pembayaran ganti ban Rp 200.000 berhasil")!!.category)
    }

    @Test
    fun seaBankIsNotMistakenForTires() {
        val shopee = TransactionNotificationParser.parseWithSource(
            "SeaBank",
            "SeaBank",
            "Pembayaran Rp 50.000 ke Shopee berhasil",
        )!!
        assertEquals("Belanja", shopee.category)
        val other = TransactionNotificationParser.parseWithSource(
            "SeaBank",
            "SeaBank",
            "Transfer ke BUDI Rp 50.000 berhasil",
        )!!
        assertEquals("Lainnya", other.category)
    }

    @Test
    fun keepsPaymentsThatMentionAPromo() {
        val extra = parse("Pembayaran Rp25.000 di KOPI KENANGAN berhasil, kamu dapat voucher Rp5.000!")!!
        assertEquals(25_000L, extra.amount)
        assertEquals("KOPI KENANGAN", extra.title)
        assertEquals(
            20_000L,
            parse("Voucher Rp 5.000 terpakai. Pembayaran Rp 20.000 berhasil")!!.amount,
        )
        assertEquals(
            45_000L,
            parse("Pembayaran Rp 45.000 berhasil dengan diskon Rp 5.000")!!.amount,
        )
        assertEquals(
            30_000L,
            parse("Rp30.000 ke TOKO MAJU. Yuk klaim promo hingga Rp10.000!", "Pembayaran Berhasil")!!.amount,
        )
    }

    @Test
    fun keepsPaymentsWithASecurityFooter() {
        val tx = parse("Pembayaran Rp 25.000 berhasil. Jangan berikan kode OTP kepada siapa pun.")!!
        assertEquals(25_000L, tx.amount)
        assertEquals(80_000L, parse("Pembayaran Rp 80.000 di HOTPOT KITA berhasil")!!.amount)
    }

    @Test
    fun ignoresOffersThatSoundLikePayments() {
        assertNull(parse("Promo! Pembayaran berhasil min. Rp 50.000 dapat cashback"))
        assertNull(parse("Pembayaran berhasil! Kamu dapat voucher Rp 5.000"))
        assertNull(parse("Dapatkan voucher Rp 50.000 setiap transfer berhasil"))
        assertNull(parse("Kode OTP 123456 untuk pembayaran Rp 25.000. Jangan bagikan ke siapa pun"))
    }
}
