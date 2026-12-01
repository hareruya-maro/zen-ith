import SwiftUI

@main
struct ZenIthApp: App {
    @Environment(\.openWindow) private var openWindow
    private static let mainWindowID = "main"

    @StateObject private var settings: AppSettings
    @StateObject private var scannerViewModel: ScannerViewModel

    init() {
        let appSettings = AppSettings()
        _settings = StateObject(wrappedValue: appSettings)
        _scannerViewModel = StateObject(wrappedValue: ScannerViewModel(settings: appSettings))
        _ = SoftwareUpdaterManager.shared
    }

    var body: some Scene {
        Window("Zen-ith", id: Self.mainWindowID) {
            MainWindowView(viewModel: scannerViewModel, settings: settings)
                .frame(minWidth: 720, minHeight: 480)
        }
        .defaultSize(width: 1040, height: 720)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MainWindowView(viewModel: scannerViewModel, settings: settings) {
                openWindow(id: Self.mainWindowID)
                NSApp.activate()
            }
            .frame(width: 520, height: 600)
        } label: {
            MenuBarLabelView(
                viewModel: scannerViewModel,
                settings: settings
            )
        }
        .menuBarExtraStyle(.window)
    }
}
