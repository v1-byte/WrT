package com.frostbyte.wrt.overlay

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Kolom W Engine yang bisa diatur seperti crop: tarik tepi, sudut, atau tengah. Layar uji 1000 x 2000 px,
 * batas terkecil 240 x 150 px.
 */
class PanelBoundsTest {
    private val sw = 1000
    private val sh = 2000
    private val minW = 240
    private val minH = 150
    private val start = PanelBox(100, 50, 400, 450) // 300 x 400

    private fun drag(h: PanelHandle, dx: Int, dy: Int) =
        PanelBounds.drag(start, h, dx, dy, sw, sh, minW, minH)

    @Test fun rightEdgeGrowsWidthOnly() {
        assertEquals(PanelBox(100, 50, 600, 450), drag(PanelHandle.RIGHT, 200, 999))
    }

    @Test fun bottomEdgeGrowsHeightOnly() {
        assertEquals(PanelBox(100, 50, 400, 650), drag(PanelHandle.BOTTOM, 999, 200))
    }

    @Test fun leftEdgeStopsAtMinimumWidth() {
        val b = drag(PanelHandle.LEFT, 500, 0)
        assertEquals(minW, b.width)
        assertEquals(400, b.right) // sisi kanan tidak ikut bergerak
    }

    @Test fun topEdgeStopsAtMinimumHeight() {
        val b = drag(PanelHandle.TOP, 0, 900)
        assertEquals(minH, b.height)
        assertEquals(450, b.bottom)
    }

    @Test fun cornerMovesTwoSides() {
        assertEquals(PanelBox(100, 50, 500, 200), drag(PanelHandle.BOTTOM_RIGHT, 100, -1000))
    }

    @Test fun edgesCannotLeaveTheScreen() {
        val b = drag(PanelHandle.TOP_LEFT, -500, -500)
        assertEquals(0, b.left)
        assertEquals(0, b.top)
        val c = drag(PanelHandle.BOTTOM_RIGHT, 5000, 5000)
        assertEquals(sw, c.right)
        assertEquals(sh, c.bottom)
    }

    @Test fun moveKeepsSizeAndStaysOnScreen() {
        assertEquals(PanelBox(700, 1600, 1000, 2000), drag(PanelHandle.MOVE, 5000, 5000))
        assertEquals(PanelBox(0, 0, 300, 400), drag(PanelHandle.MOVE, -5000, -5000))
        val b = drag(PanelHandle.MOVE, 30, -20)
        assertEquals(300, b.width)
        assertEquals(400, b.height)
    }

    @Test fun dragUsesTotalDeltaFromStart() {
        // Dua gerakan berturut-turut dari kotak awal yang sama memberi hasil yang sama dengan satu gerakan total.
        assertEquals(drag(PanelHandle.RIGHT, 120, 0), drag(PanelHandle.RIGHT, 120, 0))
        assertEquals(PanelBox(100, 50, 520, 450), drag(PanelHandle.RIGHT, 120, 0))
    }

    @Test fun fitShrinksOversizedBoxToScreen() {
        assertEquals(
            PanelBox(0, 0, 1000, 2000),
            PanelBounds.fit(PanelBox(-50, -20, 1500, 2500), sw, sh, minW, minH)
        )
    }

    @Test fun fitRaisesTinyBoxToMinimum() {
        assertEquals(
            PanelBox(10, 10, 250, 160),
            PanelBounds.fit(PanelBox(10, 10, 50, 40), sw, sh, minW, minH)
        )
    }

    @Test fun fitPullsBoxBackAfterRotation() {
        // Kotak 300 x 400 di (800, 1900) jelas keluar layar: ditarik masuk tanpa mengubah ukuran.
        assertEquals(
            PanelBox(700, 1600, 1000, 2000),
            PanelBounds.fit(PanelBox(800, 1900, 1100, 2300), sw, sh, minW, minH)
        )
    }

    @Test fun hitFindsEdgesCornersAndCenter() {
        val w = 300f
        val h = 400f
        val s = 20f
        assertEquals(PanelHandle.LEFT, PanelBounds.hit(5f, 200f, w, h, s))
        assertEquals(PanelHandle.RIGHT, PanelBounds.hit(295f, 200f, w, h, s))
        assertEquals(PanelHandle.TOP, PanelBounds.hit(150f, 5f, w, h, s))
        assertEquals(PanelHandle.BOTTOM, PanelBounds.hit(150f, 395f, w, h, s))
        assertEquals(PanelHandle.TOP_LEFT, PanelBounds.hit(5f, 5f, w, h, s))
        assertEquals(PanelHandle.TOP_RIGHT, PanelBounds.hit(295f, 5f, w, h, s))
        assertEquals(PanelHandle.BOTTOM_LEFT, PanelBounds.hit(5f, 395f, w, h, s))
        assertEquals(PanelHandle.BOTTOM_RIGHT, PanelBounds.hit(290f, 390f, w, h, s))
        assertEquals(PanelHandle.MOVE, PanelBounds.hit(150f, 200f, w, h, s))
    }

    @Test fun cornerZoneIsLargerThanEdgeZone() {
        // 25 px dari kiri dan atas: di luar zona tepi (20) tetapi di dalam zona sudut (32).
        assertEquals(PanelHandle.TOP_LEFT, PanelBounds.hit(25f, 5f, 300f, 400f, 20f))
        assertEquals(PanelHandle.MOVE, PanelBounds.hit(150f, 25f, 300f, 400f, 20f))
    }

    @Test fun defaultBoxIsCenteredAtTop() {
        // Kepadatan 2: 320 x 380 dp = 640 x 760 px, dengan tepi atas 8 px.
        assertEquals(PanelBox(220, 8, 860, 768), PanelBounds.defaultBox(1080, 2200, 2f, 8))
    }

    @Test fun defaultBoxNeverExceedsSmallScreen() {
        val b = PanelBounds.defaultBox(400, 600, 2f, 8)
        assertEquals(true, b.width <= 400)
        assertEquals(true, b.height <= 600)
        assertEquals(true, b.left >= 0 && b.top >= 0 && b.right <= 400 && b.bottom <= 600)
    }

    @Test fun encodeDecodeRoundTrip() {
        assertArrayEquals(intArrayOf(10, 20, 330, 400), PanelBounds.decode(PanelBounds.encode(10, 20, 330, 400)))
    }

    @Test fun decodeRejectsBrokenText() {
        assertNull(PanelBounds.decode(null))
        assertNull(PanelBounds.decode(""))
        assertNull(PanelBounds.decode("1,2,3"))
        assertNull(PanelBounds.decode("a,b,c,d"))
        assertNull(PanelBounds.decode("5,5,5,9")) // lebar nol
        assertNull(PanelBounds.decode("5,9,10,9")) // tinggi nol
    }
}
