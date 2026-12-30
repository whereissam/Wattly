package tw.wattly.mobile.core

import android.content.Context

/** Saved cable measurements, newest first. Kept on the device only. */
class CableStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("cables", Context.MODE_PRIVATE)

    fun load(): List<CableResult> = CableResult.listFromJson(prefs.getString(KEY, null))

    fun save(list: List<CableResult>) {
        prefs.edit().putString(KEY, CableResult.listToJson(list)).apply()
    }

    private companion object { const val KEY = "results" }
}
