import SwiftUI

/// Settings section: share this Mac's charging and USB-C data with the iPhone app.
struct PhoneLinkSection: View {
    @ObservedObject private var link = PhoneLink.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(Image(systemName: "iphone"), "iPhone App")

            GroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    SectionToggleRow(Image(systemName: "dot.radiowaves.left.and.right"), "Share with iPhone",
                                     tooltip: "Lets the Wattly iPhone app on the same Wi-Fi show this Mac's charging, its USB-C ports, and the cable your iPhone is plugged into.",
                                     isOn: Binding(get: { link.isEnabled }, set: { link.setEnabled($0) }))

                    if link.isEnabled {
                        Divider()
                        SectionRow(Image(systemName: "number"), "Pairing Code") {
                            HStack(spacing: 8) {
                                Text(link.code)
                                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                                    .textSelection(.enabled)
                                Button {
                                    link.regenerateCode()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .buttonStyle(.borderless)
                                .help(Text(localized: "New code"))
                            }
                        }
                        Text(localized: "Open Wattly on your iPhone, choose this Mac, and enter the code.")
                            .scaledFont(.caption)
                            .foregroundStyle(.secondary)
                        if let error = link.lastError {
                            Text(error).scaledFont(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }
}
