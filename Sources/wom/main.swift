import Foundation
import WOMCore

// wom: WindowsOnMac komut satırı aracı.
// Geliştirdiğiniz Windows programlarını betiklerden / derleme sonrasında test etmek için.

let usage = """
wom \(WOMVersion.current), WindowsOnMac komut satırı aracı

KULLANIM
  wom run [seçenekler] <dosya.exe|.msi|.bat|.lnk> [program argümanları...]
      -b, --bottle <ad>      Kullanılacak ortam (varsayılan: varsayılan ortam)
      -d, --debug <değer>    WINEDEBUG (ör. "+seh,+loaddll"; "-all" sessiz)
      -e, --env KEY=VALUE    Ek ortam değişkeni (tekrarlanabilir)
      -C, --cwd <klasör>     Çalışma klasörü (varsayılan: dosyanın klasörü)
          --dll <override>   WINEDLLOVERRIDES ekle (ör. "d3d11=n,b")
          --log <dosya>      Çıktıyı ayrıca bu dosyaya yaz
      Program bitince wom aynı çıkış koduyla çıkar; betiklerde test için uygundur.

  wom bottles                        Ortamları listele
  wom create <ad> [--windows win10] [--engine <no|id>]
                                     Yeni ortam oluştur ve hazırla
  wom delete <ad> --yes              Ortamı sil
  wom default-bottle <ad>            Varsayılan ortamı ayarla
  wom path [-b <ad>]                 Ortamın klasör yolunu yazdır
  wom env [-b <ad>]                  Kabuk için export satırları: eval "$(wom env)"
  wom kill [-b <ad>]                 Ortamdaki tüm Windows süreçlerini durdur

  wom engines                        Wine motorlarını listele
  wom install-engine [stable|devel|staging] [--list]
                                     Wine motoru indir ve kur
  wom add-engine <yol>               Var olan bir Wine kurulumunu ekle
  wom default-engine <no|id>         Varsayılan motoru ayarla

  wom winecfg|regedit|taskmgr|control|cmd|uninstaller|explorer|notepad|winver [-b <ad>]
                                     Wine aracını aç

  wom version                        Sürümü yazdır
"""

// MARK: - Yardımcılar

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func describe(_ error: Error) -> String {
    if let cli = error as? CLIError { return cli.description }
    if let localized = error as? LocalizedError, let text = localized.errorDescription { return text }
    return error.localizedDescription
}

func printErr(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

final class Arguments {
    private(set) var items: [String]
    init(_ items: [String]) { self.items = items }

    var isEmpty: Bool { items.isEmpty }

    func next() -> String? {
        items.isEmpty ? nil : items.removeFirst()
    }

    /// `--name value` ya da `-n value` biçimindeki seçeneği çıkarır.
    func option(_ names: String...) throws -> String? {
        guard let index = items.firstIndex(where: { names.contains($0) }) else { return nil }
        guard index + 1 < items.count else { throw CLIError("\(items[index]) bir değer bekliyor") }
        let value = items[index + 1]
        items.removeSubrange(index...(index + 1))
        return value
    }

    func flag(_ names: String...) -> Bool {
        guard let index = items.firstIndex(where: { names.contains($0) }) else { return false }
        items.remove(at: index)
        return true
    }
}

final class Context {
    var settings = WOMSettings.load()
    let store = BottleStore()
    lazy var engines: [WineEngine] = EngineLocator.discover(settings: settings)
    lazy var bottles: [Bottle] = store.loadAll()

    func engine(for bottle: Bottle?) throws -> WineEngine {
        guard let engine = EngineLocator.resolve(preferredID: bottle?.engineID, settings: settings, engines: engines) else {
            throw CLIError("Wine motoru bulunamadı. Önce `wom install-engine` çalıştırın veya uygulamadan bir motor kurun.")
        }
        return engine
    }

    func findEngine(_ query: String) -> WineEngine? {
        if let number = Int(query), number >= 1, number <= engines.count {
            return engines[number - 1]
        }
        if let match = engines.first(where: { $0.id == query }) { return match }
        let lowered = query.lowercased()
        return engines.first(where: { $0.displayName.lowercased().contains(lowered) })
    }

    func bottle(named name: String?) async throws -> Bottle {
        if let name {
            guard let bottle = store.find(name, in: bottles) else {
                throw CLIError("Ortam bulunamadı: \(name). Mevcut ortamlar için: wom bottles")
            }
            return bottle
        }
        if let id = settings.defaultBottleID, let bottle = bottles.first(where: { $0.id == id }) {
            return bottle
        }
        if bottles.count == 1 { return bottles[0] }
        if bottles.isEmpty {
            printErr("Henüz ortam yok; \"Varsayılan\" adlı bir ortam oluşturuluyor…")
            let created = try await createBottle(name: "Varsayılan", windows: .win10, engineQuery: nil)
            settings.defaultBottleID = created.id
            try settings.save()
            return created
        }
        throw CLIError("Birden fazla ortam var; -b <ad> ile seçin ya da `wom default-bottle <ad>` ile varsayılanı ayarlayın.")
    }

    func createBottle(name: String, windows: WindowsVersion, engineQuery: String?) async throws -> Bottle {
        let engine: WineEngine
        if let engineQuery {
            guard let found = findEngine(engineQuery) else { throw CLIError("Motor bulunamadı: \(engineQuery)") }
            engine = found
        } else {
            engine = try self.engine(for: nil)
        }
        let bottle = try store.create(name: name, engineID: engine.id, windowsVersion: windows)
        printErr("Ortam hazırlanıyor (\(engine.displayName)); ilk kurulum bir iki dakika sürebilir…")
        let ready = try await BottleManager.initialize(bottle, engine: engine, store: store, log: { line in
            if !line.isEmpty { printErr("  \(line)") }
        })
        bottles = store.loadAll()
        return ready
    }
}

// MARK: - Komutlar

func cmdRun(_ args: Arguments, _ ctx: Context) async throws -> Int32 {
    let bottleName = try args.option("-b", "--bottle")
    let debug = try args.option("-d", "--debug")
    let cwd = try args.option("-C", "--cwd")
    let dll = try args.option("--dll")
    let logPath = try args.option("--log")
    var env: [EnvironmentVariable] = []
    while let assignment = try args.option("-e", "--env") {
        guard let variable = EnvironmentVariable.parse(assignment) else {
            throw CLIError("Geçersiz ortam değişkeni: \(assignment) (KEY=VALUE bekleniyor)")
        }
        env.append(variable)
    }
    if args.items.first == "--" { _ = args.next() }
    guard let file = args.next() else { throw CLIError("Çalıştırılacak dosya belirtilmedi.\n\n\(usage)") }
    var programArgs = args.items
    if programArgs.first == "--" { programArgs.removeFirst() }

    let fileURL = URL(fileURLWithPath: (file as NSString).expandingTildeInPath,
                      relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)).standardizedFileURL
    guard FileManager.default.fileExists(atPath: fileURL.path) else {
        throw CLIError("Dosya bulunamadı: \(fileURL.path)")
    }

    let bottle = try await ctx.bottle(named: bottleName)
    let engine = try ctx.engine(for: bottle)
    let program = ProgramConfig(
        name: fileURL.lastPathComponent,
        path: fileURL.path,
        arguments: ShellWords.join(programArgs),
        workingDirectory: cwd.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL.path },
        environment: env,
        wineDebug: debug,
        dllOverrides: dll ?? ""
    )
    let launch = WineLaunch.forProgram(program, bottle: bottle, engine: engine, defaultWineDebug: ctx.settings.defaultWineDebug)

    if let logPath {
        let logURL = URL(fileURLWithPath: (logPath as NSString).expandingTildeInPath).standardizedFileURL
        let wine = WineProcess(launch: launch, logFileURL: logURL)
        wine.onLine = { line, stream in
            let data = Data((line + "\n").utf8)
            if stream == .stdout { FileHandle.standardOutput.write(data) } else { FileHandle.standardError.write(data) }
        }
        let done = DispatchSemaphore(value: 0)
        var code: Int32 = 0
        wine.onExit = { status in
            code = status
            done.signal()
        }
        try wine.start()
        done.wait()
        return code
    }

    let process = launch.makeProcess()
    process.standardInput = FileHandle.standardInput
    process.standardOutput = FileHandle.standardOutput
    process.standardError = FileHandle.standardError
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

func cmdBottles(_ ctx: Context) {
    if ctx.bottles.isEmpty {
        print("Henüz ortam yok. Oluşturmak için: wom create <ad>")
        return
    }
    for bottle in ctx.bottles {
        let isDefault = ctx.settings.defaultBottleID == bottle.id ? " (varsayılan)" : ""
        let engineName = ctx.engines.first(where: { $0.id == bottle.engineID })?.displayName ?? "varsayılan motor"
        print("• \(bottle.name)\(isDefault)")
        print("    \(bottle.windowsVersion.displayName), \(engineName), \(bottle.programs.count) kayıtlı program")
        print("    \(bottle.url.path)")
    }
}

func cmdEngines(_ ctx: Context) async {
    if ctx.engines.isEmpty {
        print("Wine motoru bulunamadı. Kurmak için: wom install-engine")
        return
    }
    for (index, engine) in ctx.engines.enumerated() {
        let isDefault = (ctx.settings.defaultEngineID ?? ctx.engines.first?.id) == engine.id ? " (varsayılan)" : ""
        print("\(index + 1). \(engine.displayName)\(isDefault) [\(engine.source.displayName)]")
        print("    \(engine.binDirectory.path)")
    }
}

func cmdInstallEngine(_ args: Arguments, _ ctx: Context) async throws {
    let listOnly = args.flag("--list")
    let channel = args.next()?.lowercased()
    print("Wine paketleri listeleniyor…")
    let available = try await WineCatalog.fetchAvailable()
    if listOnly {
        for item in WineCatalog.newestPerChannel(available) {
            print("• \(item.displayName) (\(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file))): \(item.channelDescription)")
        }
        return
    }
    let newest = WineCatalog.newestPerChannel(available)
    let choice: WineDownload?
    if let channel {
        choice = newest.first(where: { $0.channel == channel })
    } else {
        choice = WineCatalog.recommended(available)
    }
    guard let download = choice else {
        throw CLIError("Uygun Wine paketi bulunamadı\(channel.map { " (\($0))" } ?? "").")
    }
    print("İndiriliyor: \(download.displayName) (\(ByteCountFormatter.string(fromByteCount: download.size, countStyle: .file)))")
    var lastPercent = -1
    let engine = try await EngineInstaller.install(download) { stage in
        switch stage {
        case let .downloading(received, expected):
            guard expected > 0 else { return }
            let percent = Int(Double(received) / Double(expected) * 100)
            if percent != lastPercent && percent % 5 == 0 {
                lastPercent = percent
                printErr("  %\(percent)")
            }
        case .extracting:
            printErr("  Arşiv açılıyor…")
        case .finishing:
            break
        }
    }
    if ctx.settings.defaultEngineID == nil {
        ctx.settings.defaultEngineID = engine.id
        try ctx.settings.save()
    }
    print("Kuruldu: \(engine.displayName)\n  \(engine.binDirectory.path)")
}

func cmdTool(_ tool: WineTool, _ args: Arguments, _ ctx: Context) async throws {
    let bottle = try await ctx.bottle(named: try args.option("-b", "--bottle"))
    let engine = try ctx.engine(for: bottle)
    let launch = WineLaunch(engine: engine, bottle: bottle, arguments: tool.arguments, defaultWineDebug: ctx.settings.defaultWineDebug)
    let process = launch.makeProcess()
    process.standardOutput = FileHandle.standardOutput
    process.standardError = FileHandle.standardError
    try process.run()
    process.waitUntilExit()
}

// MARK: - Giriş noktası

func main() async -> Int32 {
    let args = Arguments(Array(CommandLine.arguments.dropFirst()))
    let ctx = Context()
    guard let command = args.next() else {
        print(usage)
        return 0
    }
    do {
        switch command {
        case "help", "-h", "--help":
            print(usage)
        case "version", "--version", "-v":
            print(WOMVersion.current)
        case "run":
            return try await cmdRun(args, ctx)
        case "bottles", "ls", "list":
            cmdBottles(ctx)
        case "create":
            let windows = try args.option("--windows", "-w").map { value -> WindowsVersion in
                guard let version = WindowsVersion(rawValue: value.lowercased()) else {
                    throw CLIError("Geçersiz Windows sürümü: \(value). Seçenekler: \(WindowsVersion.allCases.map(\.rawValue).joined(separator: ", "))")
                }
                return version
            } ?? .win10
            let engineQuery = try args.option("--engine")
            guard let name = args.next() else { throw CLIError("Ortam adı belirtilmedi: wom create <ad>") }
            let bottle = try await ctx.createBottle(name: name, windows: windows, engineQuery: engineQuery)
            if ctx.settings.defaultBottleID == nil {
                ctx.settings.defaultBottleID = bottle.id
                try ctx.settings.save()
            }
            print("Ortam oluşturuldu: \(bottle.name)\n  \(bottle.url.path)")
        case "delete", "rm":
            let confirmed = args.flag("--yes", "-y")
            guard let name = args.next() else { throw CLIError("Ortam adı belirtilmedi: wom delete <ad> --yes") }
            guard let bottle = ctx.store.find(name, in: ctx.bottles) else { throw CLIError("Ortam bulunamadı: \(name)") }
            guard confirmed else { throw CLIError("Silmeyi onaylamak için --yes ekleyin: wom delete \(ShellWords.quote(name)) --yes") }
            if let engine = try? ctx.engine(for: bottle) { await BottleManager.killAll(bottle, engine: engine) }
            try ctx.store.delete(bottle)
            print("Silindi: \(bottle.name)")
        case "default-bottle":
            guard let name = args.next() else { throw CLIError("Ortam adı belirtilmedi.") }
            guard let bottle = ctx.store.find(name, in: ctx.bottles) else { throw CLIError("Ortam bulunamadı: \(name)") }
            ctx.settings.defaultBottleID = bottle.id
            try ctx.settings.save()
            print("Varsayılan ortam: \(bottle.name)")
        case "path":
            let bottle = try await ctx.bottle(named: try args.option("-b", "--bottle"))
            print(bottle.url.path)
        case "env":
            let bottle = try await ctx.bottle(named: try args.option("-b", "--bottle"))
            let engine = try ctx.engine(for: bottle)
            let launch = WineLaunch(engine: engine, bottle: bottle, arguments: [], defaultWineDebug: ctx.settings.defaultWineDebug)
            print("export WINEPREFIX=\(ShellWords.posixQuote(bottle.url.path))")
            print("export WINEDEBUG=\(ShellWords.posixQuote(launch.resolvedWineDebug))")
            print("export WINEDLLOVERRIDES=\(ShellWords.posixQuote(launch.resolvedDllOverrides))")
            print("export PATH=\(ShellWords.posixQuote(engine.binDirectory.path)):\"$PATH\"")
            for variable in bottle.settings.environment where !variable.key.isEmpty {
                print("export \(variable.key)=\(ShellWords.posixQuote(variable.value))")
            }
        case "kill":
            let bottle = try await ctx.bottle(named: try args.option("-b", "--bottle"))
            let engine = try ctx.engine(for: bottle)
            await BottleManager.killAll(bottle, engine: engine)
            print("Durduruldu: \(bottle.name)")
        case "engines":
            await cmdEngines(ctx)
        case "install-engine":
            try await cmdInstallEngine(args, ctx)
        case "add-engine":
            guard let path = args.next() else { throw CLIError("Yol belirtilmedi: wom add-engine <yol>") }
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
            guard let engine = EngineLocator.engine(fromUserPath: url) else {
                throw CLIError("Bu konumda wine bulunamadı: \(url.path)")
            }
            if !ctx.settings.customEnginePaths.contains(url.path) {
                ctx.settings.customEnginePaths.append(url.path)
                try ctx.settings.save()
            }
            print("Eklendi: \(engine.displayName)")
        case "default-engine":
            guard let query = args.next() else { throw CLIError("Motor belirtilmedi.") }
            guard let engine = ctx.findEngine(query) else { throw CLIError("Motor bulunamadı: \(query)") }
            ctx.settings.defaultEngineID = engine.id
            try ctx.settings.save()
            print("Varsayılan motor: \(engine.displayName)")
        default:
            if let tool = WineTool(rawValue: command) {
                try await cmdTool(tool, args, ctx)
            } else {
                throw CLIError("Bilinmeyen komut: \(command)\n\n\(usage)")
            }
        }
        return 0
    } catch {
        printErr("Hata: \(describe(error))")
        return 1
    }
}

let status = await main()
exit(status)
