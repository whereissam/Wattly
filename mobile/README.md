# Wattly for phones

Charging watts (瓦數) and cable (線材) details on Android and iPhone.

What a phone app can see depends on the OS, so the two apps work differently:

| | Android | iPhone |
|---|---|---|
| Charging watts | **Measured**: battery voltage × current from `BatteryManager` | **Estimated** from 1% step timing; **measured** when plugged into a Mac running Wattly |
| Voltage / current / temperature | Yes | No |
| Charger rating | Yes (negotiated max current × voltage) | Via a Mac running Wattly |
| Cable details (e-marker rating, maker, data speed) | No OS API; **cable tester** compares cables by measured watts | Via a Mac running Wattly: plug the iPhone into the Mac |
| Language | English, 繁體中文 | English, 繁體中文 |

## Android (`android/`)

Kotlin + Jetpack Compose, minSdk 26.

- **Live**: watts into the battery, V, A, °C, plug type, charger rating, time to full, health, cycles
  (Android 14+), estimated capacity, 5-minute chart, this-charge stats (peak, average, Wh), and a one-line
  diagnosis of what limits charging (USB port, 5 V-only charger/cable, heat, >80% taper, wireless, below rating).
- **Cables**: name a cable, plug it in with the same charger, and a 25-second test records peak and average
  watts. Results are ranked so the fastest cable stands out. Stored on the phone only.

Some phones report current in mA instead of µA, or with the opposite sign; `core/Units.kt` corrects both.

```bash
cd mobile/android && ./gradlew testDebugUnitTest assembleDebug   # needs JDK 17
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

## iPhone and iPad (`ios/`)

SwiftUI, iOS 17, universal (iPhone + iPad, all orientations on iPad). Project generated with XcodeGen from `project.yml`; it uses `WattlyLinkKit` from the root package.

- **iPhone**: estimated watts, %/min, time to 80% / 100%, thermal state, Low Power Mode. Battery size comes from
  the model identifier (iPhone 12–16) and can be set by hand in About.
- **Mac**: finds Macs running Wattly on the same Wi-Fi (Bonjour `_wattly._tcp`). After entering the pairing code
  it shows the Mac's battery and charger, every USB-C port with its cable (e-marker rating, maker, data speed)
  and the charger's PD profiles, and highlights the port your iPhone is plugged into.

On the Mac: Wattly › Settings › General › iPhone App › **Share with iPhone** (off by default), then read the
6-digit code there.

**Measured iPhone watts:** iOS gives apps no power data, but a Mac can read a USB-connected iPhone's own battery
report. Install `brew install libimobiledevice` on the Mac and plug the iPhone in: the iPhone tab then shows
measured watts from the charger, into the battery and used by the phone, plus voltage, current, negotiated
charger, health and cycles.

```bash
cd mobile/ios && xcodegen generate && open WattlyPhone.xcodeproj
```

## Mac ⇄ iPhone link

`Sources/WattlyLinkKit` (macOS + iOS): `LinkSnapshot` (Codable), `LinkProtocol` (one request line
`WATTLY1 <code>`, JSON reply), `LinkServer` (Mac, `NWListener` + Bonjour) and `LinkBrowser`/`LinkClient` (phone).
It runs only on the local network; a wrong code gets an error and no data.
