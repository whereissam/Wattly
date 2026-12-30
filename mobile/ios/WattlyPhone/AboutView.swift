import SwiftUI

struct AboutView: View {
    @ObservedObject var model: PhoneBatteryModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: Binding(get: { model.capacityMah }, set: { model.customCapacityMah = $0 }), in: 1000...7000, step: 50) {
                        LabeledContent("Battery size", value: "\(model.capacityMah) mAh")
                    }
                    if model.customCapacityMah > 0 {
                        Button("Use the size for this model") { model.customCapacityMah = 0 }
                    }
                } footer: {
                    Text("Used to turn % per minute into watts. Find it under your model's tech specs if Wattly doesn't know it.")
                }
                Section("How it works") {
                    Text(Device.text("On iPhone, watts are estimated: Wattly measures how long each 1% takes and multiplies by the battery size. Expect ±20%.",
                                     "On iPad, watts are estimated: Wattly measures how long each 1% takes and multiplies by the battery size. Expect ±20%."))
                    Text(Device.text("The Mac tab shows measured numbers from a Mac running Wattly: the charger's power profiles, the cable's e-marker chip (rating, maker, speed) and the iPhone's own cable when it is plugged into the Mac.",
                                     "The Mac tab shows measured numbers from a Mac running Wattly: the charger's power profiles, the cable's e-marker chip (rating, maker, speed) and the iPad's own cable when it is plugged into the Mac."))
                    Text("Nothing leaves your devices. The Mac link stays on your local network and needs the pairing code.")
                }
            }
            .navigationTitle("About")
        }
    }
}
