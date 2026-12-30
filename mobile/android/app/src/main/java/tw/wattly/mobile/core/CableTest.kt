package tw.wattly.mobile.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * One cable measurement: plug the same charger through different cables and compare.
 * A phone cannot read a cable's e-marker, so the cable is judged by what it delivers.
 */
data class CableResult(
    val id: Long,
    val name: String,
    val measuredAtMs: Long,
    val peakWatts: Double,
    val averageWatts: Double,
    val chargerRatedWatts: Double?,
    val plug: PlugType,
    val startLevel: Int,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("name", name).put("at", measuredAtMs)
        .put("peak", peakWatts).put("avg", averageWatts)
        .put("rated", chargerRatedWatts ?: JSONObject.NULL)
        .put("plug", plug.name).put("level", startLevel)

    companion object {
        fun fromJson(o: JSONObject) = CableResult(
            id = o.getLong("id"), name = o.getString("name"), measuredAtMs = o.getLong("at"),
            peakWatts = o.getDouble("peak"), averageWatts = o.getDouble("avg"),
            chargerRatedWatts = if (o.isNull("rated")) null else o.getDouble("rated"),
            plug = runCatching { PlugType.valueOf(o.getString("plug")) }.getOrDefault(PlugType.AC),
            startLevel = o.optInt("level"),
        )

        fun listToJson(list: List<CableResult>): String = JSONArray(list.map { it.toJson() }).toString()
        fun listFromJson(json: String?): List<CableResult> {
            if (json.isNullOrBlank()) return emptyList()
            val a = runCatching { JSONArray(json) }.getOrNull() ?: return emptyList()
            return (0 until a.length()).mapNotNull { runCatching { fromJson(a.getJSONObject(it)) }.getOrNull() }
        }
    }
}

/** Collects samples for a fixed window and reduces them to a [CableResult]. */
class CableTestRun(val name: String, val durationMs: Long = 25_000) {
    private val watts = mutableListOf<Double>()
    private var startMs: Long? = null
    private var startLevel = 0
    private var rated: Double? = null
    private var plug = PlugType.NONE

    fun elapsedMs(nowMs: Long): Long = startMs?.let { nowMs - it } ?: 0

    /** Returns true when the run has collected enough. */
    fun add(s: BatterySample): Boolean {
        if (startMs == null) { startMs = s.timestampMs; startLevel = s.levelPercent }
        s.batteryWatts?.takeIf { it > 0 }?.let { watts += it }
        s.chargerRatedWatts?.let { rated = maxOf(rated ?: 0.0, it) }
        if (s.isPlugged) plug = s.plug
        return elapsedMs(s.timestampMs) >= durationMs
    }

    /** The first seconds after plugging in are negotiation; drop them when we have enough data. */
    fun result(nowMs: Long): CableResult? {
        if (watts.isEmpty()) return null
        val settled = if (watts.size > 8) watts.drop(3) else watts
        return CableResult(nowMs, name.ifBlank { "Cable" }, nowMs, settled.max(), settled.average(), rated, plug, startLevel)
    }
}
