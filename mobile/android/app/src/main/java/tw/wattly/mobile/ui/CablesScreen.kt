package tw.wattly.mobile.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import tw.wattly.mobile.R

@Composable
fun CablesScreen(state: UiState, onStart: (String) -> Unit, onCancel: () -> Unit, onDelete: (Long) -> Unit,
                 modifier: Modifier = Modifier) {
    var name by rememberSaveable { mutableStateOf("") }
    val s = state.sample
    Column(
        modifier.verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(stringResource(R.string.cables_title), color = WattlyColors.text, fontSize = 28.sp, fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(top = 16.dp))
        Text(stringResource(R.string.cables_intro), color = WattlyColors.dim, fontSize = 14.sp, lineHeight = 20.sp)

        Card {
            val test = state.cableTest
            if (test == null) {
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.cable_name_hint)) },
                    singleLine = true, modifier = Modifier.fillMaxWidth())
                val plugged = s?.isPlugged == true
                Button(onClick = { onStart(name); name = "" }, enabled = plugged, modifier = Modifier.fillMaxWidth()) {
                    Text(stringResource(R.string.cable_start))
                }
                when {
                    !plugged -> Text(stringResource(R.string.cable_plug_first), color = WattlyColors.amber, fontSize = 13.sp)
                    s != null && s.levelPercent >= 80 -> Text(stringResource(R.string.cable_high_level), color = WattlyColors.amber, fontSize = 13.sp)
                }
                when (state.lastCableMessage) {
                    "done" -> Text(stringResource(R.string.cable_done), color = WattlyColors.lime, fontSize = 13.sp)
                    "unplugged" -> Text(stringResource(R.string.cable_unplugged), color = WattlyColors.amber, fontSize = 13.sp)
                }
            } else {
                Text(stringResource(R.string.cable_testing, test.name.ifBlank { "Cable" }), color = WattlyColors.text, fontSize = 16.sp)
                Text(Fmt.watts(s?.batteryWatts), color = WattlyColors.lime, fontSize = 40.sp, fontWeight = FontWeight.Bold)
                LinearProgressIndicator(progress = { test.progress }, modifier = Modifier.fillMaxWidth())
                OutlinedButton(onClick = onCancel) { Text(stringResource(R.string.cable_cancel)) }
            }
        }

        if (state.cables.isEmpty()) {
            Text(stringResource(R.string.cable_empty), color = WattlyColors.dim, fontSize = 14.sp)
        } else {
            val best = state.cables.maxOf { it.peakWatts }.coerceAtLeast(0.1)
            state.cables.sortedByDescending { it.peakWatts }.forEachIndexed { index, c ->
                Card {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(c.name, color = WattlyColors.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                                if (index == 0 && state.cables.size > 1) {
                                    Text(stringResource(R.string.cable_best), color = WattlyColors.bg, fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold,
                                        modifier = Modifier.padding(start = 8.dp)
                                            .background(WattlyColors.lime, RoundedCornerShape(6.dp))
                                            .padding(horizontal = 6.dp, vertical = 2.dp))
                                }
                            }
                            Text(stringResource(R.string.cable_result, Fmt.watts(c.peakWatts), Fmt.watts(c.averageWatts)),
                                color = WattlyColors.dim, fontSize = 13.sp)
                            Text(listOfNotNull(plugLabel(c.plug),
                                c.chargerRatedWatts?.let { stringResource(R.string.cable_charger, Fmt.watts(it)) },
                                "${c.startLevel}%").joinToString(" · "),
                                color = WattlyColors.dim, fontSize = 12.sp)
                        }
                        TextButton(onClick = { onDelete(c.id) }) { Text(stringResource(R.string.cable_delete), color = WattlyColors.dim) }
                    }
                    Box(Modifier.fillMaxWidth().height(8.dp).background(WattlyColors.cardHigh, RoundedCornerShape(4.dp))) {
                        Box(Modifier.fillMaxWidth((c.peakWatts / best).toFloat().coerceIn(0.02f, 1f)).fillMaxHeight()
                            .background(if (index == 0) WattlyColors.lime else WattlyColors.sky, RoundedCornerShape(4.dp)))
                    }
                }
            }
        }
    }
}
