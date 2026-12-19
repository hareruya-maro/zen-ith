import SwiftUI

@main
enum EntryPoint {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--mcp" {
            MCPTransport.runStdio()
        } else {
            ZenIthApp.main()
        }
    }
}

struct ZenIthApp: App {
    @Environment(\.openWindow) private var openWindow
    private static let mainWindowID = "main"

    @StateObject private var settings: AppSettings
    @StateObject private var scannerViewModel: ScannerViewModel

    init() {
        let appSettings = AppSettings()
        _settings = StateObject(wrappedValue: appSettings)
        let scanner = ScannerViewModel(settings: appSettings)
        _scannerViewModel = StateObject(wrappedValue: scanner)
        MCPTransport.start(scanner: scanner)
        _ = SoftwareUpdaterManager.shared
    }

    var body: some Scene {
        Window("Zen-ith", id: Self.mainWindowID) {
            MainWindowView(viewModel: scannerViewModel, settings: settings)
                .frame(minWidth: 720, minHeight: 480)
                .background(MainWindowObserver())
        }
        .defaultSize(width: 1040, height: 720)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MainWindowView(viewModel: scannerViewModel, settings: settings) {
                NSApp.setActivationPolicy(.regular)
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

// メニューバーのポップオーバーや設定画面の開閉は監視しない。
struct MainWindowObserver: NSViewRepresentable {
    func makeNSView(context: Context) -> Observer { Observer() }
    func updateNSView(_ view: Observer, context: Context) {}

    final class Observer: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
            guard let window else { return }
            NSApp.setActivationPolicy(.regular)
            NotificationCenter.default.addObserver(
                self, selector: #selector(closing), name: NSWindow.willCloseNotification, object: window
            )
        }

        @objc private func closing() {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
