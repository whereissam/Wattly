package tw.wattly.mobile.core

/**
 * Stats for one plug-in: starts on the first plugged sample, resets on unplug.
 * Energy is the trapezoid integral of battery-side watts over time.
 */
data class ChargeSession(
    val startMs: Long,
    val startLevel: Int,
    val lastMs: Long,
    val lastLevel: Int,
    val lastWatts: Double?,
    val peakWatts: Double,
    val energyWh: Double,
    val wattSum: Double,
    val wattCount: Int,
) {
    val durationMs: Long get() = lastMs - startMs
    val averageWatts: Double? get() = if (wattCount > 0) wattSum / wattCount else null

    fun adding(s: BatterySample): ChargeSession {
        val w = s.batteryWatts?.takeIf { it > 0 }
        val dtHours = (s.timestampMs - lastMs).coerceAtLeast(0) / 3_600_000.0
        // Skip gaps (app in background) rather than integrating across them.
        val addWh = if (w != null && lastWatts != null && dtHours < 10.0 / 3600) (w + lastWatts) / 2 * dtHours else 0.0
        return copy(
            lastMs = s.timestampMs,
            lastLevel = s.levelPercent,
            lastWatts = w,
            peakWatts = maxOf(peakWatts, w ?: 0.0),
            energyWh = energyWh + addWh,
            wattSum = wattSum + (w ?: 0.0),
            wattCount = wattCount + if (w != null) 1 else 0,
        )
    }

    companion object {
        fun start(s: BatterySample): ChargeSession {
            val w = s.batteryWatts?.takeIf { it > 0 }
            return ChargeSession(s.timestampMs, s.levelPercent, s.timestampMs, s.levelPercent, w,
                w ?: 0.0, 0.0, w ?: 0.0, if (w != null) 1 else 0)
        }

        /** Next session state; null while unplugged. */
        fun next(current: ChargeSession?, s: BatterySample): ChargeSession? = when {
            !s.isPlugged -> null
            current == null -> start(s)
            else -> current.adding(s)
        }
    }
}
