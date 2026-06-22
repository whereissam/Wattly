# Security Policy

Aidente is a macOS battery-and-thermal manager. It ships a **privileged helper daemon
that runs as root** and writes directly to the System Management Controller (SMC) to
control charging, force-discharge, the MagSafe LED, and fan speed. Because of this, the
trust boundary between the unprivileged app and the root helper is the most
security-sensitive part of the project. This document explains that boundary, the safety
mechanisms that protect your hardware, and how to report a vulnerability.

## Reporting a Vulnerability

**Please do not open a public issue for security problems**, since that discloses the
flaw before a fix is available.

Instead, use one of these private channels:

1. **GitHub private security advisory (preferred)** — go to the repository's
   **Security → Advisories → Report a vulnerability** tab. This opens a private thread
   visible only to the maintainers.
2. **Pull request** — if you already have a fix, you may open a PR with the patch. Keep
   the description high-level (avoid a full exploit write-up in the public PR text) and
   note that it is a security fix so it can be reviewed and merged quickly.

We aim to acknowledge reports within a few days. Please include:

- affected version / commit,
- the impacted component (app, helper, CLI, widget),
- reproduction steps or a proof of concept,
- the impact you believe it has.

We will keep you updated on remediation and credit you in the release notes unless you
prefer to stay anonymous.

## Supported Versions

Security fixes are applied to the latest released version and the `main` branch. Older
builds are not patched — please update to the newest release.

## Security Model

### Privilege architecture

```
Aidente.app (user)  ─┐
aidente-cli (user)  ─┼──XPC──▶  AidenteHelper (root)  ──▶  SMC hardware
AidenteWidget (user)─┘                 │
                                       └── audit log, watchdog, thermal guard
```

- The app, CLI, and widget run as the normal user and **cannot touch the SMC directly**
  for privileged writes. All privileged operations go through the helper.
- The helper is installed as a privileged LaunchDaemon and exposes a single Mach service
  (`tw.aidente.helper`) over `NSXPCConnection`.
- The XPC protocol (`AidenteHelperProtocol`) is a fixed, narrow surface. There is **no
  generic "write any SMC key" call** exposed over XPC — only specific, validated
  operations (set charge limit, inhibit charging, force discharge, MagSafe LED, fan
  policy, reset, plus read-only diagnostics).

### Client authentication (XPC trust boundary)

Every incoming XPC connection is verified in `HelperDelegate.verifyPeer(_:)` **before**
the connection is accepted:

- The peer is identified by its **audit token** (not its PID, which is subject to
  reuse races) and resolved to a `SecCode`, then validated against a code-signing
  requirement: it must be signed by our Apple Developer team and chain back to Apple
  (`anchor apple generic and certificate leaf[subject.OU] = "7G8HX9M7MF"`).
- The requirement is **team-scoped** so that both the signed app and the first-party
  `aidente-cli` are accepted, while any unsigned or third-party process is rejected.
- The helper **fails closed**: if the requirement cannot be built or the signature check
  does not pass, the connection is refused and the rejection is written to the audit log.
- `DEBUG` builds bypass the signature check so that unsigned local development builds can
  talk to a locally-run helper. **Release builds always enforce it.** Do not distribute
  `DEBUG` builds.

### Input validation

Privileged setters validate their arguments before writing to hardware:

- **Charge limit** is constrained to `20–100%`.
- **MagSafe LED** accepts only the known-good values (`1` auto, `3` green, `4` orange).
- **Fan policy** is decoded from JSON and rejected if malformed; requested RPMs are
  clamped to the hardware's own reported min/max for each fan.
- Operations are refused on unsupported hardware.

### Rate limiting

Privileged SMC writes are globally rate-limited (minimum interval between writes), and
the limit is **shared across all connections** so opening multiple XPC connections cannot
be used to bypass it.

### Audit logging

Every privileged operation — and every connection accept/reject — is recorded to an
append-only audit log (ring buffer, last 1000 entries) owned by the root helper. The log
records the action, the SMC key, and old/new values, and is readable through the app for
transparency.

## Hardware Safety

A legitimate, normal run of Aidente is designed not to damage the battery or the
computer. Multiple independent safety layers enforce this:

- **Watchdog / dead-man's switch.** The app sends a heartbeat every 10 s. If the helper
  stops hearing it (app crash, force-quit, hang) for 30 s, it automatically resets all
  charging controls to default — charging re-enabled, force-discharge off, LED auto.
- **Reset on every exit path.** The helper restores a safe state on startup (to clean up
  crash residue), on `SIGTERM`/`SIGINT`/`SIGHUP`, and on shutdown.
- **Always-on thermal guard for fans.** Manual fan control runs under a guard that
  **cannot be disabled**. It forces fans back to system control if any sensor sits at or
  above a hard ceiling (100 °C base, 105–110 °C for junction hot-spot sensors), and it
  **fails safe**: if there is no readable temperature while fans are under manual control,
  it immediately returns control to the system rather than risk running blind.
- **RPM clamping.** Requested fan speeds are clamped to the hardware's reported min/max,
  so a policy cannot spin a fan beyond spec or (combined with the thermal guard) silently
  stop cooling a hot machine.
- **Bounded charge control.** The charge limit is range-checked; force-discharge and
  charge-inhibit are simple toggles that the watchdog will clear if the app goes away.

Because of the client-authentication fix above, these controls can only be driven by the
genuine, signed Aidente app or CLI — not by arbitrary local processes.

## Reducing Your Own Risk

- Install Aidente only from official, signed and notarized releases.
- Keep macOS and Aidente up to date.
- The helper resets hardware to a safe state on uninstall (`prepareForUninstall`); use the
  in-app uninstall flow rather than deleting files manually so charging controls are
  cleared.

## Out of Scope

- Issues that require an attacker to already have root or physical access to an unlocked
  machine.
- Reports against `DEBUG` builds, which intentionally relax the client signature check.
