package tw.wattly.mobile.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import tw.wattly.mobile.R
import tw.wattly.mobile.core.BatterySample
import tw.wattly.mobile.core.ChargeStatus
import tw.wattly.mobile.core.Diagnosis
import tw.wattly.mobile.core.Health
import tw.wattly.mobile.core.PlugType
import java.util.Locale
import kotlin.math.abs

@Composable
fun LiveScreen(state: UiState, modifier: Modifier = Modifier) {
    val s = state.sample
    Column(
        modifier.verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Hero(s)
        if (s != null) DiagnosisCard(Diagnosis.of(s))
        Card {
            CardTitle(stringResource(R.string.last_5_min))
            WattChart(state.history)
        }
        state.session?.let { session ->
            Card {
                CardTitle(stringResource(R.string.session))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Stat(stringResource(R.string.session_duration), Fmt.duration(session.durationMs), Modifier.weight(1f))
                    Stat(stringResource(R.string.session_added), "${session.startLevel}→${session.lastLevel}%", Modifier.weight(1f))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Stat(stringResource(R.string.session_peak), Fmt.watts(session.peakWatts), Modifier.weight(1f))
                    Stat(stringResource(R.string.session_avg), Fmt.watts(session.averageWatts), Modifier.weight(1f))
                    Stat("Wh", Fmt.wh(session.energyWh), Modifier.weight(1f))
                }
            }
        }
        if (s != null) {
            Card {
                CardTitle(stringResource(R.string.charger))
                KeyValue(stringResource(R.string.charger), plugLabel(s.plug))
                val rated = s.chargerRatedWatts
                if (rated != null) {
                    KeyValue(
                        stringResource(R.string.charger_rating),
                        stringResource(R.string.charger_rating_detail, Fmt.watts(rated),
                            String.format(Locale.US, "%.0f V", s.chargerMaxVolts ?: 5.0),
                            Fmt.milliamps(s.chargerMaxMilliamps?.toDouble())),
                    )
                }
                if (s.timeToFullMs != null) KeyValue(stringResource(R.string.time_to_full), Fmt.duration(s.timeToFullMs))
            }
            Card {
                CardTitle(stringResource(R.string.battery_details))
                KeyValue(stringResource(R.string.voltage), Fmt.volts(s.volts))
                KeyValue(stringResource(R.string.current), Fmt.milliamps(s.milliamps))
                KeyValue(stringResource(R.string.temperature), Fmt.celsius(s.temperatureC))
                KeyValue(stringResource(R.string.health), healthLabel(s.health))
                s.cycleCount?.let { KeyValue(stringResource(R.string.cycles), it.toString()) }
                s.estimatedCapacityMah?.let { KeyValue(stringResource(R.string.capacity), "$it mAh") }
                s.technology?.takeIf { it.isNotBlank() }?.let { KeyValue(stringResource(R.string.technology), it) }
            }
        }
        Spacer(Modifier.size(8.dp))
    }
}

@Composable
private fun Hero(s: BatterySample?) {
    val w = s?.batteryWatts
    val charging = (w ?: 0.0) > 0
    Column(Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(
                if (w == null) "—" else String.format(Locale.US, if (abs(w) >= 10) "%.1f" else "%.2f", abs(w)),
                color = if (charging) WattlyColors.lime else WattlyColors.text,
                fontSize = 84.sp, fontWeight = FontWeight.Bold, letterSpacing = (-2).sp,
            )
            Text(" W", color = WattlyColors.dim, fontSize = 32.sp, modifier = Modifier.padding(bottom = 16.dp))
        }
        Text(
            stringResource(if (charging) R.string.into_battery else R.string.out_of_battery),
            color = WattlyColors.dim, fontSize = 15.sp,
        )
        if (s != null) {
            Spacer(Modifier.size(12.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Pill("${s.levelPercent}%")
                Pill(statusLabel(s.status))
                Pill(plugLabel(s.plug))
            }
        }
    }
}

@Composable
private fun Pill(text: String) {
    Text(
        text, color = WattlyColors.text, fontSize = 13.sp,
        modifier = Modifier.background(WattlyColors.cardHigh, CircleShape).padding(horizontal = 12.dp, vertical = 6.dp),
    )
}

@Composable
private fun DiagnosisCard(d: Diagnosis) {
    val (title, detail) = diagnosisText(d)
    Card {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(10.dp).background(WattlyColors.of(d.severity), CircleShape))
            Spacer(Modifier.width(10.dp))
            Text(title, color = WattlyColors.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
        }
        Text(detail, color = WattlyColors.dim, fontSize = 14.sp, lineHeight = 20.sp)
    }
}

@Composable
private fun diagnosisText(d: Diagnosis): Pair<String, String> = when (d) {
    Diagnosis.OnBattery -> stringResource(R.string.dx_on_battery) to stringResource(R.string.dx_on_battery_detail)
    Diagnosis.Full -> stringResource(R.string.dx_full) to stringResource(R.string.dx_full_detail)
    Diagnosis.PluggedNotCharging -> stringResource(R.string.dx_not_charging) to stringResource(R.string.dx_not_charging_detail)
    Diagnosis.UsbPort -> stringResource(R.string.dx_usb_port) to stringResource(R.string.dx_usb_port_detail)
    is Diagnosis.BasicCharging -> stringResource(R.string.dx_basic, Fmt.watts(d.ratedWatts)) to stringResource(R.string.dx_basic_detail)
    is Diagnosis.Hot -> stringResource(R.string.dx_hot, Fmt.celsius(d.temperatureC)) to stringResource(R.string.dx_hot_detail)
    is Diagnosis.Tapering -> stringResource(R.string.dx_taper, d.levelPercent) to stringResource(R.string.dx_taper_detail)
    is Diagnosis.Wireless -> stringResource(R.string.dx_wireless) to stringResource(R.string.dx_wireless_detail)
    is Diagnosis.Good -> stringResource(R.string.dx_good, Fmt.watts(d.watts)) to stringResource(R.string.dx_good_detail, Fmt.watts(d.ratedWatts))
    is Diagnosis.BelowRating -> stringResource(R.string.dx_below, Fmt.watts(d.watts), Fmt.watts(d.ratedWatts)) to stringResource(R.string.dx_below_detail)
    is Diagnosis.Measuring -> stringResource(R.string.dx_measuring) to stringResource(R.string.dx_measuring_detail)
}

@Composable
fun plugLabel(p: PlugType) = stringResource(
    when (p) {
        PlugType.NONE -> R.string.plug_none
        PlugType.AC -> R.string.plug_ac
        PlugType.USB -> R.string.plug_usb
        PlugType.WIRELESS -> R.string.plug_wireless
        PlugType.DOCK -> R.string.plug_dock
    }
)

@Composable
private fun statusLabel(s: ChargeStatus) = stringResource(
    when (s) {
        ChargeStatus.CHARGING -> R.string.status_charging
        ChargeStatus.DISCHARGING -> R.string.status_discharging
        ChargeStatus.NOT_CHARGING -> R.string.status_not_charging
        ChargeStatus.FULL -> R.string.status_full
        ChargeStatus.UNKNOWN -> R.string.status_unknown
    }
)

@Composable
private fun healthLabel(h: Health) = stringResource(
    when (h) {
        Health.GOOD -> R.string.health_good
        Health.OVERHEAT -> R.string.health_overheat
        Health.DEAD -> R.string.health_dead
        Health.OVER_VOLTAGE -> R.string.health_over_voltage
        Health.COLD -> R.string.health_cold
        Health.FAILURE -> R.string.health_failure
        Health.UNKNOWN -> R.string.health_unknown
    }
)
