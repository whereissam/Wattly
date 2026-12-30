package tw.wattly.mobile.core

/** Where the phone's power is coming from. */
enum class PlugType { NONE, AC, USB, WIRELESS, DOCK }

enum class ChargeStatus { CHARGING, DISCHARGING, NOT_CHARGING, FULL, UNKNOWN }

enum class Health { GOOD, OVERHEAT, DEAD, OVER_VOLTAGE, COLD, FAILURE, UNKNOWN }

/** One reading of the phone's battery and charger, in normalised units. */
data class BatterySample(
    val timestampMs: Long,
    val levelPercent: Int,
    val status: ChargeStatus,
    val plug: PlugType,
    val health: Health,
    /** Battery voltage in volts. */
    val volts: Double?,
    /** Battery current in mA, positive = charging. */
    val milliamps: Double?,
    val temperatureC: Double?,
    /** Charger rating from the max charging current/voltage extras, in watts. */
    val chargerRatedWatts: Double?,
    val chargerMaxMilliamps: Int?,
    val chargerMaxVolts: Double?,
    val cycleCount: Int?,
    val estimatedCapacityMah: Int?,
    /** Framework's estimate in ms; null when unknown or not charging. */
    val timeToFullMs: Long?,
    val technology: String?,
) {
    val isPlugged: Boolean get() = plug != PlugType.NONE

    /** Power flowing into (positive) or out of (negative) the battery, in watts. */
    val batteryWatts: Double?
        get() = if (volts != null && milliamps != null) volts * milliamps / 1000.0 else null
}
