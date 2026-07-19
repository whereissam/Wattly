import Foundation
import CIOKit

/// Abstraction over the IORegistry so `USBConnectionScanner` can be tested
/// without touching real hardware. `[[String: Any]]` is not `Sendable`, so
/// this protocol is intentionally synchronous — no `async`, no crossing
/// actor boundaries with the raw dictionaries themselves.
public protocol IORegistryReading: Sendable {
    /// Returns the CFProperties dictionary for every registered IOKit service
    /// whose class is `className` (or a subclass of it — `IOServiceMatching`
    /// matches on `IOProviderClass`, which IOKit resolves against the class
    /// hierarchy, so e.g. `"AppleHPMInterface"` also matches the concrete
    /// `AppleHPMInterfaceType10`/`AppleHPMInterfaceType11` services actually
    /// registered on hardware).
    func nodes(matching className: String) -> [[String: Any]]
}

/// Reads real IORegistry nodes via IOKit. Unprivileged — no root, no helper.
///
/// Degrades gracefully: any failure (matching dictionary can't be built, the
/// service lookup fails, an individual entry's properties can't be read)
/// silently contributes nothing rather than throwing or crashing. This
/// mirrors `BatteryReader`'s IOKit error handling in `BatteryKit`.
public struct IORegistryReader: IORegistryReading {
    public init() {}

    public func nodes(matching className: String) -> [[String: Any]] {
        guard let matchDict = IOServiceMatching(className) else { return [] }

        var iterator: io_iterator_t = 0
        let matchResult = IOServiceGetMatchingServices(kIOMainPortDefault, matchDict, &iterator)
        guard matchResult == kIOReturnSuccess else { return [] }
        defer { IOObjectRelease(iterator) }

        var result: [[String: Any]] = []
        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            var propsUnmanaged: Unmanaged<CFMutableDictionary>?
            let propsResult = IORegistryEntryCreateCFProperties(service, &propsUnmanaged, kCFAllocatorDefault, 0)
            guard propsResult == kIOReturnSuccess,
                  let dict = propsUnmanaged?.takeRetainedValue() as? [String: Any] else { continue }
            result.append(dict)
        }
        return result
    }
}
