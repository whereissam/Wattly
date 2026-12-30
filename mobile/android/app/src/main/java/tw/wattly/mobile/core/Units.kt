package tw.wattly.mobile.core

import kotlin.math.abs

/**
 * Turns the raw numbers Android OEMs report into consistent units.
 *
 * `BatteryManager.BATTERY_PROPERTY_CURRENT_NOW` is documented as microamps with
 * positive meaning "into the battery", but in practice:
 *  - some phones report milliamps instead of microamps;
 *  - Pixels (and others) report charging current as a negative number.
 * Pure functions so the rules can be unit-tested without a device.
 */
object Units {
    /** Below this magnitude a CURRENT_NOW value is read as mA, not µA (10 mA in µA is implausible while active). */
    private const val MILLIAMP_THRESHOLD = 10_000

    /**
     * Battery current in mA, positive = into the battery. `null` when unreadable.
     * [charging]/[discharging] come from the battery status and fix the sign, because
     * the sign convention differs between vendors.
     */
    fun batteryCurrentMilliamps(raw: Int?, charging: Boolean, discharging: Boolean): Double? {
        if (raw == null || raw == Int.MIN_VALUE || raw == 0) return null
        val magnitudeMa = if (abs(raw) < MILLIAMP_THRESHOLD) abs(raw).toDouble() else abs(raw) / 1000.0
        return when {
            charging -> magnitudeMa
            discharging -> -magnitudeMa
            else -> if (raw < 0) -magnitudeMa else magnitudeMa
        }
    }

    /** `EXTRA_VOLTAGE` is mV on almost every phone; a few report volts or µV. Returns volts. */
    fun batteryVolts(raw: Int?): Double? {
        if (raw == null || raw <= 0) return null
        return when {
            raw < 100 -> raw.toDouble()              // already volts
            raw > 100_000 -> raw / 1_000_000.0       // µV
            else -> raw / 1000.0                     // mV
        }
    }

    /**
     * Rated charger power from the hidden `max_charging_current` (µA) and
     * `max_charging_voltage` (µV) extras, the same numbers Android Settings uses for
     * "Charging rapidly". A voltage of 0 means 5 V, as in the framework's BatteryService.
     */
    fun chargerRatedWatts(maxCurrentMicroamps: Int?, maxVoltageMicrovolts: Int?): Double? {
        if (maxCurrentMicroamps == null || maxCurrentMicroamps <= 0) return null
        val volts = if (maxVoltageMicrovolts == null || maxVoltageMicrovolts <= 0) 5.0
                    else maxVoltageMicrovolts / 1_000_000.0
        return maxCurrentMicroamps / 1_000_000.0 * volts
    }

    /** Full-charge capacity estimate in mAh from the charge counter (µAh) and level. */
    fun estimatedCapacityMah(chargeCounterMicroampHours: Int?, levelPercent: Int): Int? {
        if (chargeCounterMicroampHours == null || chargeCounterMicroampHours <= 0 || levelPercent < 5) return null
        return (chargeCounterMicroampHours / 1000.0 / (levelPercent / 100.0)).toInt()
    }
}
