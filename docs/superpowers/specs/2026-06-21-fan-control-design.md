# Fan Control for Aidente — Design Spec

**Date:** 2026-06-21
**Status:** Approved (build)
**Source material:** Ported from [smctl](https://github.com/leaperone/smctl) (MIT) — `SMCCore/FanControl.swift`, `SMCCore/SMCDataDecoder.swift`, `PolicyEngine/PolicyEngine.swift`. Ported files carry an MIT attribution header.

## 1. Goal & Scope

Add Apple Silicon fan control to Aidente: manual RPM targets, an editable temp→RPM **curve editor**, and named presets (Quiet / Auto / Full), driven by an always-on thermal-safety control loop in the root helper.

**In scope**
- Harden the SMC layer: typed data decoder (`flt`/`fpe2`/`sp78`/`ui*`/`si*`), multi-byte verified writes, fan + sensor key catalog.
- Fan capability detection (number of fans, mode keys, Ftst availability, hot-spot sensors).
- Fan control loop in `AidenteHelper` (1 s cadence): curve evaluation + thermal safety guard.
- XPC additions for multi-byte fan reads/writes and fan status.
- Curve-editor UI in the app, presets, live RPM/temp readout, capability gating.
- JSON persistence for curves (Application Support) + `@AppStorage` for selected mode/profile.
- Unit tests for all pure logic (curve engine, safety guard, decoder, reconciler).

**Out of scope (later specs):** TOML alerts/policy engine, fan widgets, Intel fan control, battery calibrate.

## 2. Hardware Behavior

- **MacBook Pro (Apple Silicon):** full fan control. Capability detection picks the direct mode-key write path, falling back to the Ftst-unlock path.
- **MacBook Air (Apple Silicon):** fanless. Detection reports zero controllable fans; UI shows "This Mac has no controllable fans" and all fan features disable gracefully.
- **Intel / unknown:** sensors read-only at most; no fan control.

## 3. Architecture (fits existing CSMCKit → SMCKit → BatteryKit → AidenteKit layering)

**SMCKit (raw I/O additions)**
- `SMCDataDecoder` (ported): decode raw bytes by SMC type to a typed value.
- `SMCClient` extension: typed read helper; multi-byte verified write (read-back + settle window), reusing the existing verification philosophy.

**AidenteKit (pure policy — no SMC dependency, fully testable)**
- `FanCurve`, `FanCurvePoint`, `FanCurveEngine` (interpolation, hysteresis, slew limiting) — ported.
- `FanSafetyGuard` (ceiling, hot-spot allowance, latch, debounce, blind=unsafe) — ported, **cannot be disabled**.
- `FanStartupReconciler` (restore auto if fans left in manual/Ftst with no local policy) — ported.
- `FanProfileStore`: JSON persistence of curves in Application Support.

**BatteryKit (hardware controller)**
- `FanController` (ported, adapted to `SMCClient`): read fan status, set manual RPM, unlock manual mode (direct→Ftst), restore auto, clear Ftst.
- `FanCapabilities`: detection of fan count, per-fan keys, Ftst availability, sensor keys (extends `HardwareDetector`).

**AidenteHelper (root daemon)**
- `FanControlLoop`: 1 s tick — read sensors → `FanCurveEngine` → `FanSafetyGuard` → write target or force auto.
- Startup reconciliation via `FanStartupReconciler`.
- **Termination hooks**: on exit / uninstall / crash, restore all fans to auto + clear Ftst ("never leave a brick").

**XPC (`HelperProtocol`)** — bump `kAidenteHelperProtocolVersion` to 7. Add:
- `getFanStatus(reply: (Data?, NSError?))` — JSON `[FanStatus]` + sensor temps + guard state.
- `setFanMode(modeJSON: Data, reply: (NSError?))` — auto | manual(rpm) | curve(curve).
- multi-byte `readSMCValue(key:) -> Data` / `writeSMCValue(key:bytes:)` for typed fan I/O.

**App UI**
- `FanControlView`: capability-gated. Preset buttons (Quiet/Auto/Full), manual RPM slider, interactive temp→RPM curve editor (draggable points, hysteresis), live actual/target RPM + aggregated temp.

## 4. Safety Invariants (hard requirements)

1. **Always-on thermal guard** in the helper, 1 s cadence; base ceiling 100 °C, hot-spot (`Tp*`) allowance to 110 °C, hard cap 105/110 °C; 2-tick debounce; release hysteresis 5 °C. Cannot be disabled.
2. **Blind = unsafe:** no readable temperature while manual is active → force auto + latch.
3. **Verified writes:** every fan/mode write is read back; failures surface as errors, never silent no-ops.
4. **Restore on exit:** termination hooks + startup reconciliation guarantee the system regains fan control if the helper dies.
5. **Capability gating:** unsupported hardware degrades to read-only/disabled with an explicit message.

## 5. Testing

- Pure logic ported with smctl's test intent: curve interpolation, aggregation, hysteresis, slew; safety guard trip/latch/release/debounce/blind; startup reconciliation; decoder per type and byte order.
- `FanController` tested against a mock SMC backend (direct success, direct-fail→Ftst fallback, restore).

## 6. Build Order

1. Pure logic + decoder into AidenteKit/SMCKit, with tests. ← start here
2. `FanController` + capability detection in BatteryKit, with mock-backend tests.
3. XPC protocol v7 + helper loop + termination/startup hooks.
4. App `FanControlView` (presets → slider → curve editor).
5. Manual hardware verification on a MacBook Pro; confirm Air degrades cleanly.
