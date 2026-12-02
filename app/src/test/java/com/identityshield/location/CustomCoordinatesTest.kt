package com.frostbyte.identityshield.location

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

class CustomCoordinatesTest {
    @Test
    fun parseAcceptsTrimmedCoordinatesAndRangeBoundaries() {
        assertEquals(CustomCoordinates(-90.0, 180.0), CustomCoordinates.parse(" -90 ", "180 "))
        assertEquals(CustomCoordinates(90.0, -180.0), CustomCoordinates.parse("90", "-180"))
    }

    @Test
    fun parseRejectsMalformedAndOutOfRangeValues() {
        assertNull(CustomCoordinates.parse("north", "10"))
        assertNull(CustomCoordinates.parse("10", "east"))
        assertNull(CustomCoordinates.parse("90.0001", "0"))
        assertNull(CustomCoordinates.parse("0", "-180.0001"))
    }

    @Test
    fun parseRejectsNonFiniteCoordinates() {
        assertNull(CustomCoordinates.parse("NaN", "0"))
        assertNull(CustomCoordinates.parse("0", "Infinity"))
    }

    @Test
    fun constructorRejectsInvalidCoordinates() {
        assertThrows(IllegalArgumentException::class.java) { CustomCoordinates(91.0, 0.0) }
        assertThrows(IllegalArgumentException::class.java) { CustomCoordinates(0.0, Double.NaN) }
    }
}
