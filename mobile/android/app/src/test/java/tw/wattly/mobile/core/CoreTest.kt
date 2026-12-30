package tw.wattly.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UnitsTest {
    @Test fun microampsAreConvertedAndPixelNegativeChargingIsFlipped() {
        assertEquals(1500.0, Units.batteryCurrentMilliamps(-1_500_000, charging = true, discharging = false)!!, 0.001)
    }

    @Test fun milliampReportingPhonesAreDetected() {
        assertEquals(1500.0, Units.batteryCurrentMilliamps(1500, charging = true, discharging = false)!!, 0.001)
    }

    @Test fun dischargingIsNegativeWhateverTheVendorSign() {
        assertEquals(-400.0, Units.batteryCurrentMilliamps(400_000, charging = false, discharging = true)!!, 0.001)
    }

    @Test fun unreadableCurrentIsNull() {
        assertNull(Units.batteryCurrentMilliamps(Int.MIN_VALUE, true, false))
        assertNull(Units.batteryCurrentMilliamps(0, true, false))
    }

    @Test fun voltageUnits() {
        assertEquals(4.2, Units.batteryVolts(4200)!!, 1e-9)
        assertEquals(4.2, Units.batteryVolts(4_200_000)!!, 1e-9)
        assertEquals(4.0, Units.batteryVolts(4)!!, 1e-9)
        assertNull(Units.batteryVolts(-1))
    }

    @Test fun chargerRatingDefaultsToFiveVolts() {
        assertEquals(10.0, Units.chargerRatedWatts(2_000_000, 0)!!, 1e-9)
        assertEquals(27.0, Units.chargerRatedWatts(3_000_000, 9_000_000)!!, 1e-9)
        assertNull(Units.chargerRatedWatts(-1, 9_000_000))
    }

    @Test fun capacityFromChargeCounter() {
        assertEquals(4000, Units.estimatedCapacityMah(2_000_000, 50))
        assertNull(Units.estimatedCapacityMah(2_000_000, 2))
    }
}

class DiagnosisTest {
    private fun sample(
        level: Int = 50, plug: PlugType = PlugType.AC, status: ChargeStatus = ChargeStatus.CHARGING,
        volts: Double? = 4.0, ma: Double? = 5000.0, temp: Double? = 30.0, rated: Double? = 27.0,
    ) = BatterySample(0, level, status, plug, Health.GOOD, volts, ma, temp, rated, null, null, null, null, null, null)

    @Test fun unplugged() = assertEquals(Diagnosis.OnBattery, Diagnosis.of(sample(plug = PlugType.NONE)))
    @Test fun full() = assertEquals(Diagnosis.Full, Diagnosis.of(sample(level = 100)))
    @Test fun usbPort() = assertEquals(Diagnosis.UsbPort, Diagnosis.of(sample(plug = PlugType.USB)))
    @Test fun heatWinsOverEverythingElse() = assertTrue(Diagnosis.of(sample(temp = 42.0)) is Diagnosis.Hot)
    @Test fun basicFiveVolt() = assertTrue(Diagnosis.of(sample(rated = 5.0)) is Diagnosis.BasicCharging)
    @Test fun taperAbove80() = assertTrue(Diagnosis.of(sample(level = 85)) is Diagnosis.Tapering)
    @Test fun goodAt20of27W() = assertTrue(Diagnosis.of(sample()) is Diagnosis.Good)
    @Test fun belowRating() = assertTrue(Diagnosis.of(sample(ma = 2000.0)) is Diagnosis.BelowRating)
    @Test fun missingRatingIsMeasuring() = assertTrue(Diagnosis.of(sample(rated = null)) is Diagnosis.Measuring)
}

class SessionTest {
    private fun s(t: Long, w: Double, plugged: Boolean = true) = BatterySample(
        t, 50, ChargeStatus.CHARGING, if (plugged) PlugType.AC else PlugType.NONE, Health.GOOD,
        4.0, w * 250, null, null, null, null, null, null, null, null)

    @Test fun integratesEnergyAndTracksPeak() {
        var session: ChargeSession? = null
        for (i in 0..3600) session = ChargeSession.next(session, s(i * 1000L, 10.0))
        assertEquals(10.0, session!!.energyWh, 0.01)
        assertEquals(10.0, session.peakWatts, 1e-9)
        assertEquals(10.0, session.averageWatts!!, 1e-9)
    }

    @Test fun unplugEndsSession() = assertNull(ChargeSession.next(ChargeSession.start(s(0, 5.0)), s(1000, 0.0, plugged = false)))

    @Test fun gapsAreNotIntegrated() {
        val a = ChargeSession.start(s(0, 10.0))
        assertEquals(0.0, a.adding(s(60_000, 10.0)).energyWh, 1e-9)
    }
}

class CableTestRunTest {
    @Test fun dropsNegotiationSecondsAndFinishes() {
        val run = CableTestRun("A", durationMs = 10_000)
        var done = false
        for (i in 0..10) {
            val w = if (i < 3) 2.0 else 18.0
            done = run.add(BatterySample(i * 1000L, 40, ChargeStatus.CHARGING, PlugType.AC, Health.GOOD,
                4.0, w * 250, null, 20.0, null, null, null, null, null, null))
        }
        assertTrue(done)
        val r = run.result(11_000)!!
        assertEquals(18.0, r.peakWatts, 1e-9)
        assertEquals(18.0, r.averageWatts, 1e-9)
        assertEquals(20.0, r.chargerRatedWatts!!, 1e-9)
    }

    @Test fun jsonRoundTrip() {
        val r = CableResult(1, "Anker", 2, 20.5, 18.0, null, PlugType.AC, 30)
        assertEquals(listOf(r), CableResult.listFromJson(CableResult.listToJson(listOf(r))))
    }
}
