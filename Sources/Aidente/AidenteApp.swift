import SwiftUI
import AidenteKit

@main
struct AidenteApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover(viewModel: viewModel)
                .frame(width: 320)
        } label: {
            MenuBarIcon(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)

        Settings {
            PreferencesView(viewModel: viewModel)
        }
    }
}
