package vn.xedap.guard

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OffNagTest {
    private val m = 60_000L

    /** Chạy từng phút, trả về các phút có nhắc */
    private fun run(n: OffNag, from: Int, to: Int, busy: Boolean = false, using: Boolean = false, min: Int = 30) =
        (from until to).filter { n.feed(1000 + it * m, busy, using, min) }

    @Test fun nhacToiDaBaLan() = assertEquals(listOf(30, 60, 90), run(OffNag(), 0, 400))

    @Test fun dangCanhHoacTatThiKhongNhac() {
        assertTrue(run(OffNag(), 0, 200, busy = true).isEmpty())
        assertTrue(run(OffNag(), 0, 200, min = 0).isEmpty())
        assertTrue(run(OffNag(), 0, 200, using = true).isEmpty())
    }

    @Test fun moAppThiDemLaiTuLucRoiApp() {
        val n = OffNag()
        run(n, 0, 20)
        run(n, 20, 25, using = true)
        assertEquals(listOf(55), run(n, 25, 80))
    }

    @Test fun deChayTiepThiThoiChoToiKhiCanhXeLai() {
        val n = OffNag()
        assertEquals(listOf(30), run(n, 0, 31))
        n.keepOn()
        assertNull(n.dueAt(30))
        assertTrue(run(n, 31, 200).isEmpty())
        run(n, 200, 205, busy = true)
        assertEquals(listOf(235), run(n, 205, 240))
    }

    @Test fun mayNguLauKhongNhacDon() {
        val n = OffNag()
        assertFalse(n.feed(1000, false, false, 30))
        assertTrue(n.feed(1000 + 65 * m, false, false, 30))
        assertFalse(n.feed(1000 + 66 * m, false, false, 30))
        assertEquals(1000 + 90 * m, n.dueAt(30))
    }
}
