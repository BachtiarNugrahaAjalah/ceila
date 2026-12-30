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
}
