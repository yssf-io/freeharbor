import QBitMacCore
import SwiftUI

struct ExternalOpenEvent: Equatable {
    let id = UUID()
    let urls: [URL]
}

enum AppWindowID {
    static let main = "main-freeharbor"
}

@main
struct QBitMacApp: App {
    @StateObject private var model = AppState()
    @State private var openEvent: ExternalOpenEvent?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        WindowGroup("FreeHarbor", id: AppWindowID.main) {
            ContentView(openEvent: $openEvent)
                .environmentObject(model)
                .onAppear {
                    appDelegate.model = model
                    appDelegate.openURLsHandler = { urls in
                        openEvent = ExternalOpenEvent(urls: urls)
                    }
                    appDelegate.reopenMainWindowHandler = {
                        openWindow(id: AppWindowID.main)
                    }
                    Task { await model.start() }
                }
        }
        .defaultSize(width: 1_180, height: 720)
        .windowToolbarStyle(.unified)
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About FreeHarbor") {
                    openWindow(id: AboutView.windowID)
                }
            }
        }

        Window("About FreeHarbor", id: AboutView.windowID) {
            AboutView()
        }
        .windowResizability(.contentSize)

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
    var reopenMainWindowHandler: (() -> Void)?
    private var isTerminating = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // SwiftPM executables have no Info.plist and otherwise default to an accessory app.
        NSApplication.shared.setActivationPolicy(.regular)
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApplication.shared.applicationIconImage = AppIconProvider.image
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        application.activate(ignoringOtherApps: true)
        openURLsHandler?(urls)
        reopenMainWindowIfNeeded(in: application)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let miniaturized = mainWindows(in: sender).first(where: \.isMiniaturized) {
            miniaturized.deminiaturize(nil)
            miniaturized.makeKeyAndOrderFront(nil)
            sender.activate(ignoringOtherApps: true)
            return false
        }
        if !flag || !hasVisibleMainWindow(in: sender) {
            reopenMainWindowHandler?()
            sender.activate(ignoringOtherApps: true)
            return false
        }
        return true
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        !hasVisibleMainWindow(in: sender)
    }

    private func mainWindows(in application: NSApplication) -> [NSWindow] {
        application.windows.filter { window in
            window.identifier?.rawValue.hasPrefix(AppWindowID.main) == true
        }
    }

    private func hasVisibleMainWindow(in application: NSApplication) -> Bool {
        mainWindows(in: application).contains { $0.isVisible && $0.canBecomeMain }
    }

    private func reopenMainWindowIfNeeded(in application: NSApplication) {
        if let miniaturized = mainWindows(in: application).first(where: \.isMiniaturized) {
            miniaturized.deminiaturize(nil)
            miniaturized.makeKeyAndOrderFront(nil)
            return
        }
        if !hasVisibleMainWindow(in: application) {
            reopenMainWindowHandler?()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing the window keeps transfers running. Cmd+Q remains the explicit full shutdown.
        false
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
