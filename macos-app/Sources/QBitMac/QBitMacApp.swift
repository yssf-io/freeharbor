import QBitMacCore
import SwiftUI

struct ExternalOpenEvent: Equatable {
    let id = UUID()
    let urls: [URL]
}

@main
struct QBitMacApp: App {
    @StateObject private var model = AppState()
    @State private var openEvent: ExternalOpenEvent?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("QBitMac") {
            ContentView(openEvent: $openEvent)
                .environmentObject(model)
                .onAppear {
                    appDelegate.model = model
                    appDelegate.openURLsHandler = { urls in
                        openEvent = ExternalOpenEvent(urls: urls)
                    }
                    Task { await model.start() }
                }
        }
        .defaultSize(width: 1_180, height: 720)
        .windowToolbarStyle(.unified)
        .handlesExternalEvents(matching: [])

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppState?
    var openURLsHandler: (([URL]) -> Void)?
    private var isTerminating = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // SwiftPM executables have no Info.plist and otherwise default to an accessory app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        application.activate(ignoringOtherApps: true)
        openURLsHandler?(urls)
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        !sender.windows.contains { $0.isVisible && $0.canBecomeMain }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, !isTerminating else {
            return isTerminating ? .terminateLater : .terminateNow
        }
        isTerminating = true
        Task {
            await model.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
