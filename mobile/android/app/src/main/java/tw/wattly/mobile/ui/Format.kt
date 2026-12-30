package tw.wattly.mobile.ui

import java.util.Locale
import kotlin.math.abs

object Fmt {
    fun watts(w: Double?): String = when {
        w == null -> "—"
        abs(w) >= 10 -> String.format(Locale.US, "%.1f W", w)
        else -> String.format(Locale.US, "%.2f W", w)
    }
    fun volts(v: Double?) = v?.let { String.format(Locale.US, "%.2f V", it) } ?: "—"
    fun milliamps(ma: Double?) = ma?.let {
        if (abs(it) >= 1000) String.format(Locale.US, "%.2f A", it / 1000) else String.format(Locale.US, "%.0f mA", it)
    } ?: "—"
    fun celsius(c: Double?) = c?.let { String.format(Locale.US, "%.1f °C", it) } ?: "—"
    fun wh(v: Double) = String.format(Locale.US, "%.2f Wh", v)
    fun duration(ms: Long?): String {
        if (ms == null || ms <= 0) return "—"
        val m = ms / 60_000
        return if (m >= 60) "${m / 60} h ${m % 60} min" else if (m > 0) "$m min" else "${ms / 1000} s"
    }
}
