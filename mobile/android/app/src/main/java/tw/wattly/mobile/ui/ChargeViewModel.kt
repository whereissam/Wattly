package tw.wattly.mobile.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import tw.wattly.mobile.core.BatteryReader
import tw.wattly.mobile.core.BatterySample
import tw.wattly.mobile.core.CableResult
import tw.wattly.mobile.core.CableStore
import tw.wattly.mobile.core.CableTestRun
import tw.wattly.mobile.core.ChargeSession

data class CableTestState(val name: String, val progress: Float)

data class UiState(
    val sample: BatterySample? = null,
    /** Battery-side watts for the last [HISTORY_SECONDS] seconds, oldest first. */
    val history: List<Float> = emptyList(),
    val session: ChargeSession? = null,
    val cableTest: CableTestState? = null,
    val cables: List<CableResult> = emptyList(),
    val lastCableMessage: String? = null,
)

const val HISTORY_SECONDS = 300

class ChargeViewModel(app: Application) : AndroidViewModel(app) {
    private val reader = BatteryReader(app)
    private val store = CableStore(app)
    private val _state = MutableStateFlow(UiState(cables = store.load()))
    val state: StateFlow<UiState> = _state

    private var polling: Job? = null
    private var run: CableTestRun? = null

    /** Poll once a second while the UI is visible. */
    fun start() {
        if (polling?.isActive == true) return
        polling = viewModelScope.launch {
            while (isActive) {
                tick()
                delay(1000)
            }
        }
    }

    fun stop() { polling?.cancel(); polling = null }

    private fun tick() {
        val s = reader.read() ?: return
        val w = (s.batteryWatts ?: 0.0).toFloat()
        var finished: CableResult? = null
        run?.let { r ->
            if (!s.isPlugged) {
                run = null
                _state.update { it.copy(cableTest = null, lastCableMessage = "unplugged") }
            } else if (r.add(s)) {
                finished = r.result(s.timestampMs)
                run = null
            }
        }
        _state.update { st ->
            val cables = finished?.let { listOf(it) + st.cables } ?: st.cables
            st.copy(
                sample = s,
                history = (st.history + w).takeLast(HISTORY_SECONDS),
                session = ChargeSession.next(st.session, s),
                cableTest = run?.let { CableTestState(it.name, (it.elapsedMs(s.timestampMs).toFloat() / it.durationMs).coerceIn(0f, 1f)) },
                cables = cables,
                lastCableMessage = if (finished != null) "done" else st.lastCableMessage,
            )
        }
        finished?.let { store.save(_state.value.cables) }
    }

    fun startCableTest(name: String) {
        run = CableTestRun(name.trim())
        _state.update { it.copy(cableTest = CableTestState(name, 0f), lastCableMessage = null) }
    }

    fun cancelCableTest() {
        run = null
        _state.update { it.copy(cableTest = null) }
    }

    fun deleteCable(id: Long) {
        _state.update { it.copy(cables = it.cables.filterNot { c -> c.id == id }) }
        store.save(_state.value.cables)
    }
}
