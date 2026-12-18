import AppKit
import SwiftUI
import WOMCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            AppModel.shared.start()
        }
    }

    /// Finder'da "Birlikte Aç → WindowsOnMac" ya da Dock'a sürükleme.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            AppModel.shared.start()
            AppModel.shared.handleOpen(urls: urls)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct WindowsOnMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("WindowsOnMac", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1120, height: 720)
        .commands {
            AppCommands(model: model)
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

@MainActor
struct AppCommands: Commands {
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Güncellemeleri Denetle…") {
                Task { await model.checkForUpdates(manual: true) }
            }
            Button(model.cliInstalled ? "Komut Satırı Aracı Yüklü ✓" : "Komut Satırı Aracını Yükle…") {
                model.installCLI()
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Yeni Ortam…") {
                model.showNewBottle = true
            }
            .keyboardShortcut("n", modifiers: [.command])
            .disabled(model.engines.isEmpty)

            Button("Program Çalıştır…") {
                model.chooseAndRun(in: model.selectedBottle)
            }
            .keyboardShortcut("o", modifiers: [.command])
            .disabled(model.bottles.isEmpty)
        }

        CommandMenu("Ortam") {
            let bottle = model.selectedBottle
            Button("C: Sürücüsünü Finder'da Aç") {
                if let bottle { SystemActions.open(bottle.driveC) }
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(bottle == nil)

            Button("Terminal'de Aç") {
                if let bottle { model.openTerminal(for: bottle) }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(bottle == nil)

            Divider()

            ForEach(WineTool.allCases) { tool in
                Button(tool.title) {
                    if let bottle { model.runTool(tool, in: bottle) }
                }
                .disabled(bottle == nil)
            }

            Divider()

            Button("Tüm Windows Programlarını Durdur") {
                if let bottle { model.killAll(in: bottle) }
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            .disabled(bottle == nil)
        }

        CommandGroup(replacing: .help) {
            Button("WindowsOnMac Sürümleri (GitHub)") {
                SystemActions.open(AppUpdateChecker.releasesPage)
            }
            Button("Günlük Klasörünü Aç") {
                try? WOMPaths.ensureDirectory(WOMPaths.logs)
                SystemActions.open(WOMPaths.logs)
            }
        }
    }
}
