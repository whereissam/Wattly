package tw.wattly.mobile.core

/**
 * What is limiting charging right now, as one headline. Mirrors the Mac app's
 * `ChargingDiagnostics`, adapted to what a phone can see: the charger's rating and the
 * power actually going into the battery (a phone cannot read a cable's e-marker).
 * Pure and deterministic — no Android types.
 */
sealed class Diagnosis(val severity: Severity) {
    enum class Severity { GOOD, INFO, WARNING }

    data object OnBattery : Diagnosis(Severity.INFO)
    data object Full : Diagnosis(Severity.GOOD)
    data object PluggedNotCharging : Diagnosis(Severity.INFO)
    /** Plugged into a computer or a plain USB port. */
    data object UsbPort : Diagnosis(Severity.WARNING)
    /** No fast-charge negotiation: charger, cable or both only do basic 5 V. */
    data class BasicCharging(val ratedWatts: Double) : Diagnosis(Severity.WARNING)
    data class Hot(val temperatureC: Double) : Diagnosis(Severity.WARNING)
    /** Above ~80 % the battery itself asks for less power. */
    data class Tapering(val levelPercent: Int) : Diagnosis(Severity.INFO)
    data class Wireless(val watts: Double?) : Diagnosis(Severity.INFO)
    data class Good(val watts: Double, val ratedWatts: Double) : Diagnosis(Severity.GOOD)
    data class BelowRating(val watts: Double, val ratedWatts: Double) : Diagnosis(Severity.INFO)
    data class Measuring(val watts: Double?) : Diagnosis(Severity.INFO)

    companion object {
        const val HOT_CELSIUS = 40.0
        const val TAPER_PERCENT = 80
        /** At or below this rating a charger negotiated nothing beyond USB default/BC 1.2. */
        const val BASIC_WATTS = 7.5
        /** Battery-side power at or above this share of the rating counts as "charging well". */
        const val GOOD_FRACTION = 0.6

        fun of(s: BatterySample): Diagnosis {
            if (!s.isPlugged) return OnBattery
            if (s.status == ChargeStatus.FULL || s.levelPercent >= 100) return Full
            if (s.status == ChargeStatus.NOT_CHARGING) return PluggedNotCharging
            val watts = s.batteryWatts?.takeIf { it > 0 }
            if (s.temperatureC != null && s.temperatureC >= HOT_CELSIUS) return Hot(s.temperatureC)
            if (s.plug == PlugType.WIRELESS) return Wireless(watts)
            if (s.plug == PlugType.USB) return UsbPort
            val rated = s.chargerRatedWatts
            if (rated != null && rated <= BASIC_WATTS) return BasicCharging(rated)
            if (s.levelPercent >= TAPER_PERCENT) return Tapering(s.levelPercent)
            if (watts == null || rated == null) return Measuring(watts)
            return if (watts >= rated * GOOD_FRACTION) Good(watts, rated) else BelowRating(watts, rated)
        }
    }
}
