import XCTest
@testable import WOMCore

/// Geçici klasörde sahte Wine kurulumları ve ortamlar üzerinde çalışan testler.
class TempDirTestCase: XCTestCase {
    var temp: URL!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("wom-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temp)
    }

    /// `<root>/<name>.app/Contents/Resources/wine/bin/wine` sahte motorunu oluşturur.
    /// Sahte `wine`, argümanlarını ve WINEPREFIX'i yazdırıp WOM_EXIT koduyla çıkar.
    @discardableResult
    func makeFakeWineApp(in root: URL, name: String = "Wine Devel", version: String = "11.23") throws -> URL {
        let app = root.appendingPathComponent("\(name).app", isDirectory: true)
        let bin = app.appendingPathComponent("Contents/Resources/wine/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleName": name, "CFBundleShortVersionString": version]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        try writeScript(bin.appendingPathComponent("wine"), """
        #!/bin/sh
        echo "args:$*"
        echo "prefix:$WINEPREFIX"
        echo "debug:$WINEDEBUG"
        echo "cwd:$(pwd)"
        echo "custom:$WOM_CUSTOM"
        echo "stderr-line" 1>&2
        printf "no-newline"
        exit ${WOM_EXIT:-0}
        """)
        try writeScript(bin.appendingPathComponent("wineserver"), "#!/bin/sh\nexit 0\n")
        return app
    }

    func writeScript(_ url: URL, _ content: String) throws {
        try content.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
}

final class EngineLocatorTests: TempDirTestCase {
    func testDiscoversAppBundleWithInfoPlist() throws {
        let apps = temp.appendingPathComponent("Applications", isDirectory: true)
        try makeFakeWineApp(in: apps)
        // Wine ile başlamayan uygulamalar yok sayılır.
        try makeFakeWineApp(in: apps, name: "Other", version: "1")
        let engines = EngineLocator.discover(settings: WOMSettings(),
                                             managedRoot: temp.appendingPathComponent("none"),
                                             applicationFolders: [apps],
                                             homebrewBinFolders: [])
        XCTAssertEqual(engines.count, 1)
        XCTAssertEqual(engines.first?.name, "Wine Devel")
        XCTAssertEqual(engines.first?.version, "11.23")
        XCTAssertEqual(engines.first?.displayName, "Wine Devel 11.23")
        XCTAssertEqual(engines.first?.source, .application)
        XCTAssertEqual(engines.first?.wineExecutable.lastPathComponent, "wine")
        XCTAssertEqual(engines.first?.appBundle?.lastPathComponent, "Wine Devel.app")
    }

    func testManagedAndCustomAndDeduplication() throws {
        let managed = temp.appendingPathComponent("Engines", isDirectory: true)
        let folder = managed.appendingPathComponent("wine-devel-11.23", isDirectory: true)
        let app = try makeFakeWineApp(in: folder)
        // Aynı motor özel yol olarak da eklense tek görünmeli.
        let settings = WOMSettings(customEnginePaths: [app.path, temp.appendingPathComponent("yok").path])
        let engines = EngineLocator.discover(settings: settings, managedRoot: managed, applicationFolders: [], homebrewBinFolders: [])
        XCTAssertEqual(engines.count, 1)
        XCTAssertEqual(engines.first?.source, .managed)
    }

    func testUserPathVariants() throws {
        let app = try makeFakeWineApp(in: temp)
        let bin = app.appendingPathComponent("Contents/Resources/wine/bin")
        XCTAssertNotNil(EngineLocator.engine(fromUserPath: app))
        XCTAssertNotNil(EngineLocator.engine(fromUserPath: bin))
        XCTAssertNotNil(EngineLocator.engine(fromUserPath: bin.appendingPathComponent("wine")))
        XCTAssertNotNil(EngineLocator.engine(fromUserPath: temp)) // içinde .app olan klasör
        XCTAssertNil(EngineLocator.engine(fromUserPath: temp.appendingPathComponent("missing")))
    }

    func testPrefersWine64WhenPresent() throws {
        let app = try makeFakeWineApp(in: temp)
        let bin = app.appendingPathComponent("Contents/Resources/wine/bin")
        try writeScript(bin.appendingPathComponent("wine64"), "#!/bin/sh\nexit 0\n")
        let engine = try XCTUnwrap(EngineLocator.engine(fromUserPath: app))
        XCTAssertEqual(engine.wineExecutable.lastPathComponent, "wine64")
    }

    func testResolvePrefersBottleThenDefault() throws {
        let a = WineEngine(name: "A", binDirectory: temp.appendingPathComponent("a"), source: .custom, version: nil)
        let b = WineEngine(name: "B", binDirectory: temp.appendingPathComponent("b"), source: .custom, version: nil)
        let settings = WOMSettings(defaultEngineID: b.id)
        XCTAssertEqual(EngineLocator.resolve(preferredID: a.id, settings: settings, engines: [a, b])?.name, "A")
        XCTAssertEqual(EngineLocator.resolve(preferredID: "missing", settings: settings, engines: [a, b])?.name, "B")
        XCTAssertEqual(EngineLocator.resolve(preferredID: nil, settings: WOMSettings(), engines: [a, b])?.name, "A")
        XCTAssertNil(EngineLocator.resolve(preferredID: nil, settings: settings, engines: []))
    }
}

final class BottleStoreTests: TempDirTestCase {
    func testCreateLoadSaveDelete() throws {
        let store = BottleStore(root: temp.appendingPathComponent("Bottles"))
        var bottle = try store.create(name: "Test Ortamı", engineID: "/x/bin", windowsVersion: .win11)
        XCTAssertEqual(bottle.url.lastPathComponent, "Test-Ortami")
        let second = try store.create(name: "Test-Ortamı", engineID: nil)
        XCTAssertEqual(second.url.lastPathComponent, "Test-Ortami-2")

        bottle.programs.append(ProgramConfig(name: "App", path: "/Users/me/App.exe", arguments: "--debug \"a b\"", watchForChanges: true))
        bottle.settings.retinaMode = true
        bottle.settings.environment = [EnvironmentVariable(key: "DOTNET_ROOT", value: "C:\\dotnet")]
        try store.save(bottle)

        let loaded = store.loadAll()
        XCTAssertEqual(loaded.count, 2)
        let reloaded = try XCTUnwrap(loaded.first(where: { $0.id == bottle.id }))
        XCTAssertEqual(reloaded.name, "Test Ortamı")
        XCTAssertEqual(reloaded.windowsVersion, .win11)
        XCTAssertEqual(reloaded.programs.first?.argumentList, ["--debug", "a b"])
        XCTAssertEqual(reloaded.programs.first?.watchForChanges, true)
        XCTAssertEqual(reloaded.settings.retinaMode, true)
        XCTAssertEqual(reloaded.settings.environment.first?.key, "DOTNET_ROOT")
        XCTAssertEqual(reloaded.url.standardizedFileURL.path, bottle.url.standardizedFileURL.path)

        XCTAssertEqual(store.find("test ortamı", in: loaded)?.id, bottle.id)
        XCTAssertEqual(store.find(bottle.id.uuidString, in: loaded)?.id, bottle.id)
        XCTAssertEqual(store.find("Test-Ortami-2", in: loaded)?.id, second.id)
        XCTAssertNil(store.find("yok", in: loaded))

        try store.delete(second)
        XCTAssertEqual(store.loadAll().count, 1)
    }

    func testTolerantDecoding() throws {
        let dir = temp.appendingPathComponent("Bottles/old", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"name": "Eski", "windowsVersion": "win95", "programs": [{"path": "/a/b.exe"}]}"#.utf8)
            .write(to: dir.appendingPathComponent(WOMPaths.metadataFileName))
        let bottle = try XCTUnwrap(BottleStore(root: temp.appendingPathComponent("Bottles")).loadAll().first)
        XCTAssertEqual(bottle.name, "Eski")
        XCTAssertEqual(bottle.windowsVersion, .win10)
        XCTAssertEqual(bottle.programs.first?.name, "b.exe")
        XCTAssertEqual(bottle.settings.commandAsControl, true)
    }

    func testAdoptExistingPrefix() throws {
        let prefix = temp.appendingPathComponent("dot-wine", isDirectory: true)
        try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true)
        let store = BottleStore(root: temp.appendingPathComponent("Bottles"))
        XCTAssertThrowsError(try store.adopt(prefix: prefix, name: "Eski", engineID: nil))
        try Data("WINE REGISTRY Version 2".utf8).write(to: prefix.appendingPathComponent("system.reg"))
        let adopted = try store.adopt(prefix: prefix, name: "Eski Wine", engineID: nil)
        XCTAssertTrue(adopted.isInitialized)
        XCTAssertEqual(store.loadAll().map(\.name), ["Eski Wine"])
        try store.delete(adopted)
        XCTAssertTrue(store.loadAll().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: prefix.appendingPathComponent("system.reg").path), "Benimsenen prefix silinmemeli")
    }

    func testSettingsRoundTrip() throws {
        let file = temp.appendingPathComponent("settings.json")
        var settings = WOMSettings.load(from: file)
        XCTAssertEqual(settings.defaultWineDebug, "fixme-all")
        settings.defaultBottleID = UUID()
        settings.customEnginePaths = ["/opt/wine"]
        try settings.save(to: file)
        XCTAssertEqual(WOMSettings.load(from: file), settings)
        try Data(#"{"checkForUpdates": false}"#.utf8).write(to: file)
        let partial = WOMSettings.load(from: file)
        XCTAssertFalse(partial.checkForUpdates)
        XCTAssertEqual(partial.defaultWineDebug, "fixme-all")
    }

    func testShortcutScanner() throws {
        let bottle = Bottle(name: "S", url: temp)
        let menu = bottle.driveC.appendingPathComponent("ProgramData/Microsoft/Windows/Start Menu/Programs/My App", isDirectory: true)
        let desktop = bottle.driveC.appendingPathComponent("users/me/Desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: menu, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
        for url in [menu.appendingPathComponent("My App.lnk"), menu.appendingPathComponent("Uninstall My App.lnk"),
                    desktop.appendingPathComponent("My App.lnk"), desktop.appendingPathComponent("Tool.lnk"),
                    desktop.appendingPathComponent("readme.txt")] {
            try Data().write(to: url)
        }
        let names = ShortcutScanner.shortcuts(in: bottle).map(\.name)
        XCTAssertEqual(names, ["My App", "Tool"])
    }
}

final class LaunchTests: TempDirTestCase {
    func makeEngineAndBottle() throws -> (WineEngine, Bottle) {
        let app = try makeFakeWineApp(in: temp)
        let engine = try XCTUnwrap(EngineLocator.engine(fromUserPath: app))
        var bottle = Bottle(name: "B", url: temp.appendingPathComponent("prefix", isDirectory: true))
        try FileManager.default.createDirectory(at: bottle.driveC, withIntermediateDirectories: true)
        bottle.settings.environment = [EnvironmentVariable(key: "WOM_CUSTOM", value: "bottle"), EnvironmentVariable(key: "", value: "x")]
        bottle.settings.dllOverrides = "d3d11=n,b"
        return (engine, bottle)
    }

    func testEnvironmentPrecedence() throws {
        var (engine, bottle) = try makeEngineAndBottle()
        let program = ProgramConfig(name: "App", path: "/work/App.exe", arguments: "-v \"x y\"",
                                    environment: [EnvironmentVariable(key: "WOM_CUSTOM", value: "program")],
                                    dllOverrides: "msvcp140=n")
        var launch = WineLaunch.forProgram(program, bottle: bottle, engine: engine, defaultWineDebug: "fixme-all")
        let env = launch.environment(base: ["PATH": "/usr/bin", "WINEPREFIX": "/stale", "WINEARCH": "win32"])
        XCTAssertEqual(env["WINEPREFIX"], bottle.url.path)
        XCTAssertNil(env["WINEARCH"])
        XCTAssertEqual(env["WINEDEBUG"], "fixme-all")
        XCTAssertEqual(env["WINEDLLOVERRIDES"], "winemenubuilder.exe=d;d3d11=n,b;msvcp140=n")
        XCTAssertEqual(env["WOM_CUSTOM"], "program")
        XCTAssertEqual(env["PATH"], engine.binDirectory.path + ":/usr/bin")
        XCTAssertNil(env[""])
        XCTAssertEqual(launch.arguments, ["/work/App.exe", "-v", "x y"])
        XCTAssertEqual(launch.workingDirectory?.path, "/work")

        bottle.settings.wineDebug = "-all"
        launch.bottle = bottle
        XCTAssertEqual(launch.resolvedWineDebug, "-all")
        launch.wineDebug = "+seh"
        XCTAssertEqual(launch.resolvedWineDebug, "+seh")
        XCTAssertTrue(launch.commandLine.contains("WINEDEBUG='+seh'"))
        XCTAssertTrue(launch.commandLine.hasPrefix("cd '/work' && "))
        _ = engine
    }

    func testWineProcessCapturesOutputAndExitCode() throws {
        let (engine, bottle) = try makeEngineAndBottle()
        let workDir = temp.appendingPathComponent("work dir", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let exe = workDir.appendingPathComponent("My App.exe")
        try Data().write(to: exe)
        let program = ProgramConfig(name: "App", path: exe.path, arguments: "--flag \"two words\"",
                                    environment: [EnvironmentVariable(key: "WOM_EXIT", value: "7")], wineDebug: "+seh")
        let launch = WineLaunch.forProgram(program, bottle: bottle, engine: engine, defaultWineDebug: "fixme-all")
        let logURL = temp.appendingPathComponent("logs/run.log")
        let wine = WineProcess(launch: launch, logFileURL: logURL)

        let lock = NSLock()
        var lines: [(String, WineProcess.Stream)] = []
        let exited = expectation(description: "exit")
        var exitCode: Int32 = -1
        wine.onLine = { line, stream in
            lock.lock(); lines.append((line, stream)); lock.unlock()
        }
        wine.onExit = { code in
            exitCode = code
            exited.fulfill()
        }
        try wine.start()
        wait(for: [exited], timeout: 10)

        lock.lock(); let captured = lines; lock.unlock()
        let stdout = captured.filter { $0.1 == .stdout }.map(\.0)
        let stderr = captured.filter { $0.1 == .stderr }.map(\.0)
        XCTAssertEqual(exitCode, 7)
        XCTAssertEqual(wine.exitCode, 7)
        XCTAssertTrue(stdout.contains("args:\(exe.path) --flag two words"), "\(stdout)")
        XCTAssertTrue(stdout.contains("prefix:\(bottle.url.path)"))
        XCTAssertTrue(stdout.contains("debug:+seh"))
        XCTAssertTrue(stdout.contains { $0.hasPrefix("cwd:") && $0.hasSuffix("work dir") }, "\(stdout)")
        XCTAssertTrue(stdout.contains("custom:bottle"))
        XCTAssertTrue(stdout.contains("no-newline"), "son satır sonu olmayan çıktı da yakalanmalı")
        XCTAssertEqual(stderr, ["stderr-line"])

        let log = try String(contentsOf: logURL, encoding: .utf8)
        XCTAssertTrue(log.contains("stderr-line"))
        XCTAssertTrue(log.contains("# Çıkış kodu: 7"))
    }

    func testProcessRunnerCollectsOutput() async throws {
        let result = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"),
                                                 arguments: ["-c", "echo one; echo two 1>&2; printf three; exit 3"])
        XCTAssertEqual(result.status, 3)
        XCTAssertEqual(Set(result.output.split(separator: "\n").map(String.init)), ["one", "two", "three"])
    }

    func testProcessRunnerDoesNotHangOnInheritedPipe() async throws {
        #if !os(macOS)
        // Linux'taki swift-corelibs-foundation, süreç bitişini torun süreçlerin de
        // devraldığı bir soket üzerinden algılar; bu davranış yalnızca macOS'ta anlamlıdır.
        throw XCTSkip("Yalnızca macOS")
        #else
        // Arka planda çıkışı açık tutan bir alt süreç (wineserver benzeri) beklemeye yol açmamalı.
        let start = Date()
        let result = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"),
                                                 arguments: ["-c", "(sleep 5; echo late) & echo early"])
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.output.contains("early"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        #endif
    }

    func testInstallArchive() async throws {
        let source = temp.appendingPathComponent("src", isDirectory: true)
        try makeFakeWineApp(in: source, name: "Wine Staging", version: "11.21")
        let archive = temp.appendingPathComponent("wine-staging-11.21-macos-x64.tar.gz")
        let tar = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/tar"),
                                              arguments: ["-czf", archive.path, "-C", source.path, "Wine Staging.app"])
        XCTAssertEqual(tar.status, 0, tar.output)

        let engines = temp.appendingPathComponent("Engines", isDirectory: true)
        let engine = try await EngineInstaller.installArchive(at: archive, folderName: "wine-staging-11.21", enginesRoot: engines)
        XCTAssertEqual(engine.displayName, "Wine Staging 11.21")
        XCTAssertTrue(engine.isAvailable)
        XCTAssertTrue(engine.binDirectory.path.contains("/Engines/wine-staging-11.21/"))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: engines.path).filter { $0.hasPrefix(".staging") }
        XCTAssertTrue(leftovers.isEmpty)

        let bad = temp.appendingPathComponent("bad.tar.gz")
        let empty = temp.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        _ = try await ProcessRunner.run(executable: URL(fileURLWithPath: "/usr/bin/tar"), arguments: ["-czf", bad.path, "-C", empty.path, "."])
        do {
            _ = try await EngineInstaller.installArchive(at: bad, folderName: "bad", enginesRoot: engines)
            XCTFail("Geçersiz arşiv kabul edilmemeli")
        } catch let error as WOMError {
            if case .archiveInvalid = error {} else { XCTFail("Beklenmeyen hata: \(error)") }
        }
    }
}
