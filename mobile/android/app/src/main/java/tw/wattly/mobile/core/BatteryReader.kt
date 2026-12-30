package tw.wattly.mobile.core

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build

/** Reads the sticky ACTION_BATTERY_CHANGED broadcast and BatteryManager properties. */
class BatteryReader(context: Context) {
    private val app = context.applicationContext
    private val manager = app.getSystemService(Context.BATTERY_SERVICE) as BatteryManager

    fun read(nowMs: Long = System.currentTimeMillis()): BatterySample? {
        val i: Intent = app.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return null
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100).takeIf { it > 0 } ?: 100
        val percent = if (level >= 0) level * 100 / scale else manager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)

        val status = when (i.getIntExtra(BatteryManager.EXTRA_STATUS, -1)) {
            BatteryManager.BATTERY_STATUS_CHARGING -> ChargeStatus.CHARGING
            BatteryManager.BATTERY_STATUS_DISCHARGING -> ChargeStatus.DISCHARGING
            BatteryManager.BATTERY_STATUS_NOT_CHARGING -> ChargeStatus.NOT_CHARGING
            BatteryManager.BATTERY_STATUS_FULL -> ChargeStatus.FULL
            else -> ChargeStatus.UNKNOWN
        }
        val plug = when (i.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)) {
            BatteryManager.BATTERY_PLUGGED_AC -> PlugType.AC
            BatteryManager.BATTERY_PLUGGED_USB -> PlugType.USB
            BatteryManager.BATTERY_PLUGGED_WIRELESS -> PlugType.WIRELESS
            8 /* BATTERY_PLUGGED_DOCK, API 33 */ -> PlugType.DOCK
            else -> PlugType.NONE
        }
        val health = when (i.getIntExtra(BatteryManager.EXTRA_HEALTH, 0)) {
            BatteryManager.BATTERY_HEALTH_GOOD -> Health.GOOD
            BatteryManager.BATTERY_HEALTH_OVERHEAT -> Health.OVERHEAT
            BatteryManager.BATTERY_HEALTH_DEAD -> Health.DEAD
            BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE -> Health.OVER_VOLTAGE
            BatteryManager.BATTERY_HEALTH_COLD -> Health.COLD
            BatteryManager.BATTERY_HEALTH_UNSPECIFIED_FAILURE -> Health.FAILURE
            else -> Health.UNKNOWN
        }
        val rawCurrent = manager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
        val ma = Units.batteryCurrentMilliamps(rawCurrent,
            charging = status == ChargeStatus.CHARGING,
            discharging = status == ChargeStatus.DISCHARGING || plug == PlugType.NONE)
        val tempTenths = i.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        // Hidden but long-standing extras (BatteryManager.EXTRA_MAX_CHARGING_CURRENT/VOLTAGE).
        val maxCurrent = i.getIntExtra("max_charging_current", -1).takeIf { it > 0 }
        val maxVoltage = i.getIntExtra("max_charging_voltage", -1).takeIf { it > 0 }
        val cycles = if (Build.VERSION.SDK_INT >= 34) i.getIntExtra(BatteryManager.EXTRA_CYCLE_COUNT, -1).takeIf { it >= 0 } else null
        val counter = manager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER).takeIf { it != Int.MIN_VALUE }
        val ttf = if (Build.VERSION.SDK_INT >= 28 && status == ChargeStatus.CHARGING)
            manager.computeChargeTimeRemaining().takeIf { it > 0 } else null

        return BatterySample(
            timestampMs = nowMs,
            levelPercent = percent,
            status = status,
            plug = plug,
            health = health,
            volts = Units.batteryVolts(i.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1)),
            milliamps = ma,
            temperatureC = if (tempTenths == Int.MIN_VALUE) null else tempTenths / 10.0,
            chargerRatedWatts = if (plug == PlugType.NONE) null else Units.chargerRatedWatts(maxCurrent, maxVoltage),
            chargerMaxMilliamps = if (plug == PlugType.NONE) null else maxCurrent?.div(1000),
            chargerMaxVolts = if (plug == PlugType.NONE) null else maxVoltage?.let { it / 1_000_000.0 } ?: maxCurrent?.let { 5.0 },
            cycleCount = cycles,
            estimatedCapacityMah = Units.estimatedCapacityMah(counter, percent),
            timeToFullMs = ttf,
            technology = i.getStringExtra(BatteryManager.EXTRA_TECHNOLOGY),
        )
    }
}
