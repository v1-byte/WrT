package com.frostbyte.wrt.overlay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/** Animasi atom/neutron: posisi harus tetap di jalurnya dan di dalam bingkai. */
class NeutronMathTest {
    @Test fun hashIsDeterministicAndInRange() {
        for (i in 0..50) for (k in 1..6) {
            val v = NeutronMath.hash(i, k)
            assertTrue(v in 0f..1f)
            assertEquals(v, NeutronMath.hash(i, k), 0f)
        }
        assertTrue(NeutronMath.hash(1, 1) != NeutronMath.hash(2, 1))
    }

    @Test fun electronStaysOnItsTiltedEllipse() {
        val rx = 100f; val ry = 38f
        for (tilt in listOf(0f, 37f, 60f, 123f, 250f)) {
            for (a in listOf(0f, 0.7f, 2f, 4.4f, 6f)) {
                val p = NeutronMath.orbitPoint(a, rx, ry, tilt)
                // Putar balik ke bingkai elips lalu uji persamaannya.
                val r = Math.toRadians(-tilt.toDouble())
                val x = p[0] * cos(r) - p[1] * sin(r)
                val y = p[0] * sin(r) + p[1] * cos(r)
                assertEquals(1.0, (x / rx) * (x / rx) + (y / ry) * (y / ry), 1e-3)
            }
        }
    }

    @Test fun ambientParticlesWrapInsideTheFrame() {
        for (i in 0 until NeutronMath.AMBIENT) {
            for (t in listOf(0f, 1.5f, 60f, 3600f, 86400f)) {
                val p = NeutronMath.ambient(i, t, 320f, 380f)
                assertTrue("x=${p[0]}", p[0] in 0f..320f)
                assertTrue("y=${p[1]}", p[1] in 0f..380f)
            }
        }
    }

    @Test fun ambientDriftsSlowly() {
        // Gerak pelan: dalam 1 detik tidak lebih dari 3% lebar.
        for (i in 0 until NeutronMath.AMBIENT) {
            val a = NeutronMath.ambient(i, 10f, 100f, 100f)
            val b = NeutronMath.ambient(i, 11f, 100f, 100f)
            val dx = abs(a[0] - b[0]); val dy = abs(a[1] - b[1])
            assertTrue(minOf(dx, 100f - dx) <= 3f && minOf(dy, 100f - dy) <= 3f)
        }
    }

    @Test fun orbitsTurnInBothDirectionsAtDifferentSpeeds() {
        val d0 = NeutronMath.electronAngle(0, 0, 1f) - NeutronMath.electronAngle(0, 0, 0f)
        val d1 = NeutronMath.electronAngle(1, 0, 1f) - NeutronMath.electronAngle(1, 0, 0f)
        assertTrue(d0 > 0f && d1 < 0f)
        assertTrue(abs(d0) > abs(d1))
    }

    @Test fun nucleonJitterIsSmall() {
        for (i in 0 until NeutronMath.NUCLEONS) for (t in listOf(0f, 3.3f, 99f)) {
            val j = NeutronMath.nucleonJitter(i, t)
            assertTrue(abs(j[0]) <= 0.12f + 1e-4f && abs(j[1]) <= 0.12f + 1e-4f)
        }
    }
}
