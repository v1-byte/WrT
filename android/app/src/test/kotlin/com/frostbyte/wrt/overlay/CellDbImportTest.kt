package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CellDbImportTest {
    private val header = "radio,mcc,net,area,cell,unit,lon,lat,range,samples,changeable,created,updated,averageSignal"
    private fun csv(vararg rows: String) = (listOf(header) + rows).joinToString("\n")

    @Test fun mengenaliHeaderDatabaseSel() {
        assertTrue(CellDbImport.looksLikeCellDb(csv("LTE,510,10,1,12345678,0,119.43,-5.14,800,3,1,0,0,0")))
        assertFalse(CellDbImport.looksLikeCellDb("[{\"id\":1}]"))
        assertFalse(CellDbImport.looksLikeCellDb("id,name,kind,lat,lon\nx,y,sensor,1,2"))
        assertFalse(CellDbImport.looksLikeCellDb(""))
    }

    @Test fun urutanKolomBebas() {
        val t = "lat,lon,cell,net,mcc,radio\n-5.14,119.43,777,10,510,LTE"
        assertTrue(CellDbImport.looksLikeCellDb(t))
        val r = CellDbImport.parse(t).rows
        assertEquals(1, r.size)
        assertEquals("777", r[0].getString("cellId"))
        assertEquals(-5.14, r[0].getDouble("lat"), 1e-9)
    }

    @Test fun barisMenjadiSiteDiimpor() {
        val o = CellDbImport.parse(csv("LTE,510,10,1,12345678,0,119.4327,-5.1477,800,3,1,0,0,0")).rows[0]
        assertEquals("db-4g-510-10-12345678", o.getString("id"))
        assertEquals("cell-site", o.getString("kind"))
        assertEquals("4G", o.getString("networkTechnology"))
        assertEquals("MCC-MNC 510-10", o.getString("operator"))
        assertEquals("12345678", o.getString("cellId"))
        assertEquals("imported", o.getString("dataSource"))
        assertTrue(o.getString("notes").contains("±800 m"))
    }

    @Test fun teknologiDipetakanDanGsmDilewati() {
        val r = CellDbImport.parse(
            csv(
                "GSM,510,10,1,111,0,119.4,-5.1,500,1,1,0,0,0",
                "UMTS,510,10,1,222,0,119.4,-5.1,500,1,1,0,0,0",
                "NR,510,10,1,333,0,119.4,-5.1,500,1,1,0,0,0",
                "CDMA,510,10,1,444,0,119.4,-5.1,500,1,1,0,0,0",
            ),
        )
        assertEquals(listOf("3G", "5G"), r.rows.map { it.getString("networkTechnology") })
        assertEquals(4, r.scanned)
        assertEquals(0, r.bad)
    }

    @Test fun barisRusakDihitungDanDilewati() {
        val r = CellDbImport.parse(
            csv(
                "LTE,510,10,1,abc,0,119.4,-5.1,500,1,1,0,0,0",
                "LTE,510,10,1,5,0,200.0,-5.1,500,1,1,0,0,0",
                "LTE,510,10,1,6,0,0.0,0.0,500,1,1,0,0,0",
                "LTE,510",
                "LTE,510,10,1,7,0,119.4,-5.1,500,1,1,0,0,0",
            ),
        )
        assertEquals(1, r.rows.size)
        assertEquals(4, r.bad)
    }

    @Test fun duplikatDibuang() {
        val row = "LTE,510,10,1,9,0,119.4,-5.1,500,1,1,0,0,0"
        assertEquals(1, CellDbImport.parse(csv(row, row)).rows.size)
    }

    @Test fun saringanJarakMengambilYangDekatDanTerdekatDulu() {
        val r = CellDbImport.parse(
            csv(
                "LTE,510,10,1,1,0,119.60,-5.14,500,1,1,0,0,0", // sekitar 20 km
                "LTE,510,10,1,2,0,119.44,-5.14,500,1,1,0,0,0", // sekitar 1 km
                "LTE,510,10,1,3,0,125.00,-5.14,500,1,1,0,0,0", // jauh sekali
            ),
            nearLat = -5.14, nearLon = 119.43, radiusKm = 25.0,
        )
        assertEquals(listOf("2", "1"), r.rows.map { it.getString("cellId") })
        assertEquals(3, r.valid)
    }

    @Test fun jumlahDibatasi() {
        val rows = (1..50).map { "LTE,510,10,1,$it,0,119.4,-5.1,500,1,1,0,0,0" }.toTypedArray()
        assertEquals(10, CellDbImport.parse(csv(*rows), maxRows = 10).rows.size)
    }
}
