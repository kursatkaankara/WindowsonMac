import AppKit
import Foundation
import UniformTypeIdentifiers
import WOMCore

/// AppKit ile ilgili yardımcılar: dosya seçiciler, Finder, Terminal, yönetici komutları.
enum SystemActions {
    static var runnableTypes: [UTType] {
        WineCommandBuilder.runnableExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
    }

    /// Çalıştırılacak Windows dosyasını seçtirir.
    @MainActor
    static func chooseWindowsFile(startingAt directory: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Çalıştırılacak Windows programını seçin"
        panel.prompt = "Seç"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = runnableTypes
        if let directory { panel.directoryURL = directory }
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func chooseDirectory(title: String, startingAt directory: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = "Seç"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if let directory { panel.directoryURL = directory }
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Wine kurulumu seçtirir (.app, klasör veya wine ikilisi).
    @MainActor
    static func chooseEngineLocation() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Wine kurulumunu seçin (.app, bin klasörü veya wine dosyası)"
        panel.prompt = "Ekle"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func chooseArchive() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Wine paketini seçin (.tar.xz / .tar.gz)"
        panel.prompt = "Kur"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    @MainActor
    static func saveText(_ text: String, suggestedName: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.plainText, .log]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Ortamın Wine ayarlarıyla hazırlanmış bir Terminal penceresi açar.
    static func openTerminal(bottle: Bottle, engine: WineEngine, defaultWineDebug: String) throws {
        let launch = WineLaunch(engine: engine, bottle: bottle, arguments: [], defaultWineDebug: defaultWineDebug)
        var lines = [
            "#!/bin/zsh",
            "export WINEPREFIX=\(ShellWords.posixQuote(bottle.url.path))",
            "export WINEDEBUG=\(ShellWords.posixQuote(launch.resolvedWineDebug))",
            "export WINEDLLOVERRIDES=\(ShellWords.posixQuote(launch.resolvedDllOverrides))",
            "export PATH=\(ShellWords.posixQuote(engine.binDirectory.path)):\"$PATH\"",
        ]
        for variable in bottle.settings.environment where !variable.key.isEmpty {
            lines.append("export \(variable.key)=\(ShellWords.posixQuote(variable.value))")
        }
        lines += [
            "cd \(ShellWords.posixQuote(bottle.driveC.path)) 2>/dev/null || cd \(ShellWords.posixQuote(bottle.url.path))",
            "clear",
            "echo " + ShellWords.posixQuote("WindowsOnMac: \(bottle.name) ortamı (\(engine.displayName))"),
            "echo " + ShellWords.posixQuote("Program çalıştırmak için: wine /yol/program.exe   ·   C: sürücüsü: $WINEPREFIX/drive_c"),
            "exec /bin/zsh -i",
        ]
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("WindowsOnMac", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("\(WOMPaths.slug(bottle.name))-terminal.command")
        try lines.joined(separator: "\n").appending("\n").write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        if FileManager.default.fileExists(atPath: terminal.path) {
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: configuration, completionHandler: nil)
        } else {
            NSWorkspace.shared.open(script)
        }
    }

    /// Kabuk komutunu yönetici izniyle çalıştırır (macOS parola penceresi açılır).
    static func runWithAdministratorPrivileges(_ command: String) async throws {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        let result = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/osascript"), arguments: ["-e", script])
        guard result.status == 0 else {
            if result.output.contains("-128") {
                throw WOMError.cancelled
            }
            throw WOMError.commandFailed(command: command, status: result.status, output: result.output)
        }
    }

    /// Uygulama paketinin içindeki `wom` aracı.
    static var bundledCLI: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/wom")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    static let cliInstallPath = "/usr/local/bin/wom"

    static var isCLIInstalled: Bool {
        guard let bundled = bundledCLI,
              let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: cliInstallPath) else {
            return false
        }
        return URL(fileURLWithPath: destination).standardizedFileURL.path == bundled.standardizedFileURL.path
    }

    /// `/usr/local/bin/wom` sembolik bağlantısını oluşturur.
    static func installCLI() async throws {
        guard let bundled = bundledCLI else {
            throw WOMError.message("Uygulama paketinde `wom` aracı bulunamadı.")
        }
        let fm = FileManager.default
        let binDir = URL(fileURLWithPath: "/usr/local/bin", isDirectory: true)
        // Yazma izni varsa parola sormadan dene.
        if fm.isWritableFile(atPath: binDir.path) {
            try? fm.removeItem(atPath: cliInstallPath)
            do {
                try fm.createSymbolicLink(atPath: cliInstallPath, withDestinationPath: bundled.path)
                return
            } catch {
                // Yönetici izniyle denemeye devam et.
            }
        }
        let command = "mkdir -p /usr/local/bin && ln -sf \(ShellWords.posixQuote(bundled.path)) \(cliInstallPath)"
        try await runWithAdministratorPrivileges(command)
    }
}
