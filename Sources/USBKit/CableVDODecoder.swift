import Foundation

/// Human-readable decode of a USB-C cable e-marker "Cable VDO" (Vendor Defined
/// Object), as reported by a cable's Discover Identity ACK during USB-PD
/// negotiation.
public struct DecodedCableVDO: Sendable {
    public let dataSpeed: DataSpeed
    public let currentAmps: Int
    public let maxVolts: Int
    public let watts: Int
    public let isActive: Bool

    public init(dataSpeed: DataSpeed, currentAmps: Int, maxVolts: Int, watts: Int, isActive: Bool) {
        self.dataSpeed = dataSpeed
        self.currentAmps = currentAmps
        self.maxVolts = maxVolts
        self.watts = watts
        self.isActive = isActive
    }
}

/// Decodes the 32-bit Passive/Active Cable VDO bitfield.
///
/// Bit layout, derived and validated against `cable-vdo-oracle.json` (real
/// cables from the WhatCable community database — every field below was
/// pinned by iterating decode output against that oracle, not copied blind
/// from the spec):
///
/// - bits `2:0` — USB Highest Speed: `0`→usb2, `1`→usb5Gbps, `2`→usb10Gbps,
///   `3`→usb4Gen3_40, `4`→usb4Gen4_80. Any other value decodes to `.unknown`.
/// - bit `3` — cable-termination flag. Every *passive* oracle row has this
///   bit clear; both *active* rows have it set. (In the PD spec this
///   position corresponds to "SOP'' Controller Present", which is Reserved
///   — and therefore always 0 — in a Passive Cable VDO, and is a real,
///   sometimes-set flag only an Active Cable VDO carries. That happens to
///   make it a reliable active/passive discriminator across the oracle.)
/// - bit `6` — VBUS Current Handling: `1`→5A, `0`→3A. The spec defines a
///   2-bit field at `6:5` (`01`=3A, `10`=5A, others reserved), but every
///   oracle row's expected current is fully predicted by bit 6 alone
///   (including rows where the full 2-bit field reads `00`, which still
///   decode to 3A) — so only bit 6 is load-bearing here.
/// - bits `10:9` — Max VBUS Voltage: `0`→20V, `1`→30V, `2`→40V, `3`→50V.
/// - watts — `min(maxVolts, 48) * currentAmps`. USB-PD caps deliverable
///   power at 48V even when the cable is rated to 50V, so a 50V/5A cable
///   reports 240W, not 250W.
public enum CableVDODecoder {
    private static let speedMask: UInt32 = 0b111
    private static let speedShift: UInt32 = 0

    private static let activeBit: UInt32 = 1 << 3

    private static let current5ABit: UInt32 = 1 << 6

    private static let voltageMask: UInt32 = 0b11
    private static let voltageShift: UInt32 = 9

    public static func decode(_ vdo: UInt32) -> DecodedCableVDO {
        let speedField = (vdo >> speedShift) & speedMask
        let dataSpeed: DataSpeed
        switch speedField {
        case 0: dataSpeed = .usb2
        case 1: dataSpeed = .usb5Gbps
        case 2: dataSpeed = .usb10Gbps
        case 3: dataSpeed = .usb4Gen3_40
        case 4: dataSpeed = .usb4Gen4_80
        default: dataSpeed = .unknown
        }

        let isActive = (vdo & activeBit) != 0

        let currentAmps = (vdo & current5ABit) != 0 ? 5 : 3

        let voltageField = (vdo >> voltageShift) & voltageMask
        let maxVolts: Int
        switch voltageField {
        case 0: maxVolts = 20
        case 1: maxVolts = 30
        case 2: maxVolts = 40
        default: maxVolts = 50
        }

        let watts = min(maxVolts, 48) * currentAmps

        return DecodedCableVDO(
            dataSpeed: dataSpeed,
            currentAmps: currentAmps,
            maxVolts: maxVolts,
            watts: watts,
            isActive: isActive
        )
    }
}
