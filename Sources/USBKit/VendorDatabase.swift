import Foundation

public struct VendorDatabase: Sendable {
    private let names: [Int: String]
    public init() {
        var map: [Int: String] = [:]
        if let url = Bundle.module.url(forResource: "usb.ids", withExtension: nil),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                if line.hasPrefix("#") || line.hasPrefix("\t") { continue }   // skip comments + product lines
                guard let tab = line.firstIndex(of: "\t") else { continue }
                let hex = line[..<tab]
                let name = line[line.index(after: tab)...].trimmingCharacters(in: .whitespaces)
                if let vid = Int(hex, radix: 16), !name.isEmpty { map[vid] = name }
            }
        }
        names = map
    }
    public func name(forVID vid: Int) -> String? { names[vid] }
}
