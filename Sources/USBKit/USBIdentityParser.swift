import Foundation

/// One physical USB-C port's Discover Identity results, decoded from
/// IORegistry's `IOPortTransportComponentCCUSBPDSOP…` nodes.
///
/// A port with an active USB-PD session exposes up to two identity nodes:
/// `SOP` (the attached device) and `SOP'` — note the trailing apostrophe —
/// (the cable's e-marker chip). This groups whichever of the two are present
/// by port number.
public struct PortIdentity: Sendable {
    public let portNumber: Int
    public let cableVID: Int?
    public let cablePID: Int?
    public let cableProductType: String?
    public let cableVDO: UInt32?
    public let deviceVID: Int?
    public let devicePID: Int?

    public init(portNumber: Int, cableVID: Int? = nil, cablePID: Int? = nil,
                cableProductType: String? = nil, cableVDO: UInt32? = nil,
                deviceVID: Int? = nil, devicePID: Int? = nil) {
        self.portNumber = portNumber
        self.cableVID = cableVID
        self.cablePID = cablePID
        self.cableProductType = cableProductType
        self.cableVDO = cableVDO
        self.deviceVID = deviceVID
        self.devicePID = devicePID
    }
}

/// Parses `IOPortTransportComponentCC…` SOP/SOP' identity nodes (as read
/// from the IORegistry) into per-port cable and device identity.
public enum USBIdentityParser {
    /// Groups raw IORegistry identity node dictionaries by port number.
    ///
    /// Nodes with a malformed or missing `Description` (no `@N` port number)
    /// are skipped rather than causing a crash; likewise any missing field
    /// on an otherwise-valid node simply yields `nil` for that field.
    public static func parse(_ nodes: [[String: Any]]) -> [Int: PortIdentity] {
        var cableVID: [Int: Int] = [:]
        var cablePID: [Int: Int] = [:]
        var cableProductType: [Int: String] = [:]
        var cableVDO: [Int: UInt32] = [:]
        var deviceVID: [Int: Int] = [:]
        var devicePID: [Int: Int] = [:]
        var portNumbers: Set<Int> = []

        for node in nodes {
            guard let description = node["Description"] as? String,
                  let port = portNumber(fromDescription: description) else { continue }
            portNumbers.insert(port)

            let metadata = node["Metadata"] as? [String: Any]
            let vid = (node["Vendor ID"] as? Int) ?? (metadata?["Vendor ID"] as? Int)
            let pid = (node["Product ID"] as? Int) ?? (metadata?["Product ID"] as? Int)

            if description.hasSuffix("SOP'") {
                cableVID[port] = vid
                cablePID[port] = pid
                if let type = (node["Product Type Description"] as? String)
                    ?? (metadata?["Product Type Description"] as? String) {
                    cableProductType[port] = type
                }
                // Discover Identity ACK order is: ID Header VDO, Cert Stat
                // VDO, Product VDO, then the Product Type (Cable) VDO(s) —
                // so the type-specific Cable VDO with the actual speed/
                // current/voltage ratings is normally the *last* element,
                // not the first (the first is the ID Header VDO, which only
                // carries vendor/product identity). Confirmed against
                // Fixtures/identity.txt.
                if let vdos = metadata?["VDOs"] as? [Any] {
                    cableVDO[port] = cableVDOValue(fromRegistryVDOs: vdos, vendorID: vid)
                }
            } else if description.hasSuffix("SOP") {
                deviceVID[port] = vid
                devicePID[port] = pid
            }
        }

        var result: [Int: PortIdentity] = [:]
        for port in portNumbers {
            result[port] = PortIdentity(
                portNumber: port,
                cableVID: cableVID[port],
                cablePID: cablePID[port],
                cableProductType: cableProductType[port],
                cableVDO: cableVDO[port],
                deviceVID: deviceVID[port],
                devicePID: devicePID[port]
            )
        }
        return result
    }

    /// Extracts the port number from a `Description` like
    /// `Port-USB-C@3/CC/SOP'`.
    ///
    /// Inlined here because `USBRegistryParser.portNumber(fromDescription:)`
    /// (a later task) doesn't exist yet; refactor to share once it lands.
    private static func portNumber(fromDescription description: String) -> Int? {
        guard let atIndex = description.firstIndex(of: "@") else { return nil }
        let afterAt = description[description.index(after: atIndex)...]
        let digits = afterAt.prefix(while: { $0.isNumber })
        return digits.isEmpty ? nil : Int(digits)
    }

    /// Picks the ratings-bearing Cable VDO out of a cable node's
    /// `Metadata.VDOs` array, scanning from the *end* backward.
    ///
    /// The array is skipped over two kinds of non-candidates rather than
    /// trusting position alone:
    /// - a placeholder/unused element, which reads as all-zero, and
    /// - the ID Header VDO, identifiable because its low 16 bits equal the
    ///   node's own `Vendor ID` (that field is present in every Discover
    ///   Identity ACK, always first, and is never the Cable VDO).
    ///
    /// If every element is zero or ID-header-shaped — including the legal
    /// case of a cable whose ACK carries only the ID Header VDO — this
    /// returns `nil` rather than fabricating a value from an unrelated VDO.
    private static func cableVDOValue(fromRegistryVDOs vdos: [Any], vendorID: Int?) -> UInt32? {
        let vendorLow16: UInt32? = {
            guard let vendorID, vendorID >= 0, vendorID <= 0xFFFF else { return nil }
            return UInt32(vendorID)
        }()
        for element in vdos.reversed() {
            guard let value = uint32(fromRegistryVDO: element), value != 0 else { continue }
            if let vendorLow16, (value & 0xFFFF) == vendorLow16 { continue }
            return value
        }
        return nil
    }

    /// Converts a registry VDO element into a `UInt32`. Registry VDOs arrive
    /// as either `NSNumber` or raw `Data` (4 bytes, decoded little-endian —
    /// confirmed against `Fixtures/identity.txt`, where e.g. the real SOP
    /// node's `<e804006c>` VDO little-endian-decodes to `0x6c0004e8`, whose
    /// low 16 bits, `0x04e8` = 1256, match that node's own "Vendor ID").
    private static func uint32(fromRegistryVDO value: Any) -> UInt32? {
        if let number = value as? NSNumber {
            return number.uint32Value
        }
        if let data = value as? Data, data.count == 4 {
            let bytes = [UInt8](data)
            return UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
        }
        return nil
    }
}
