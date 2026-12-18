import Foundation
import WOMCore

/// Günlükteki tek bir satır.
struct LogLine {
    let text: String
    let isError: Bool
}

/// Arka plandan gelen satırları biriktiren, iş parçacığı güvenli kutu.
final class LineInbox {
    private let lock = NSLock()
    private var pending: [LogLine] = []
    private var drainScheduled = false

    /// Satırı ekler; ana iş parçacığında boşaltma planlanması gerekiyorsa `true` döner.
    func append(_ line: LogLine) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pending.append(line)
        if drainScheduled { return false }
        drainScheduled = true
        return true
    }

    func take() -> [LogLine] {
        lock.lock()
        defer { lock.unlock() }
        let lines = pending
        pending.removeAll(keepingCapacity: true)
        drainScheduled = false
        return lines
    }
}

/// Uygulama içinden başlatılmış bir Windows programı ve canlı günlüğü.
final class RunSession: ObservableObject, Identifiable {
    static let maxLines = 60_000
    static let trimChunk = 10_000

    let id = UUID()
    let title: String
    let bottleID: UUID
    let bottleName: String
    let programID: UUID?
    let commandLine: String
    let logFileURL: URL?
    let startDate = Date()

    @Published private(set) var endDate: Date?
    @Published private(set) var exitCode: Int32?
    /// Görünümlerin yeniden çizilmesi için artan sayaç.
    @Published private(set) var revision = 0

    private(set) var lines: [LogLine] = []
    /// Eski satırlar silindiğinde artar (günlük görünümü baştan çizilir).
    private(set) var trimGeneration = 0

    private let process: WineProcess
    private let inbox = LineInbox()
    var onExit: ((RunSession, Int32) -> Void)?

    init(title: String, launch: WineLaunch, programID: UUID?) {
        self.title = title
        self.bottleID = launch.bottle.id
        self.bottleName = launch.bottle.name
        self.programID = programID
        self.commandLine = launch.commandLine
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let safeTitle = WOMPaths.slug(title)
        let logFile = WOMPaths.logs
            .appendingPathComponent(WOMPaths.slug(launch.bottle.name), isDirectory: true)
            .appendingPathComponent("\(formatter.string(from: Date()))-\(safeTitle).log")
        self.logFileURL = logFile
        self.process = WineProcess(launch: launch, logFileURL: logFile)
    }

    var isRunning: Bool { endDate == nil }

    var duration: TimeInterval {
        (endDate ?? Date()).timeIntervalSince(startDate)
    }

    var statusText: String {
        if let exitCode {
            return exitCode == 0 ? "Bitti (0)" : "Çıkış kodu \(exitCode)"
        }
        return "Çalışıyor"
    }

    func start() throws {
        let inbox = self.inbox
        process.onLine = { [weak self] text, stream in
            let line = LogLine(text: text, isError: stream == .stderr)
            if inbox.append(line) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    self?.drain()
                }
            }
        }
        process.onExit = { [weak self] code in
            DispatchQueue.main.async {
                guard let self else { return }
                self.drain()
                self.exitCode = code
                self.endDate = Date()
                self.onExit?(self, code)
            }
        }
        appendLocal("$ \(commandLine)", isError: false)
        try process.start()
    }

    /// Programı kapatır; 3 saniye içinde kapanmazsa zorla sonlandırır.
    func stop() {
        guard isRunning else { return }
        process.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.isRunning else { return }
            self.process.forceKill()
        }
    }

    var allText: String {
        lines.map(\.text).joined(separator: "\n")
    }

    func appendLocal(_ text: String, isError: Bool) {
        lines.append(LogLine(text: text, isError: isError))
        revision += 1
    }

    private func drain() {
        let newLines = inbox.take()
        guard !newLines.isEmpty else { return }
        lines.append(contentsOf: newLines)
        if lines.count > Self.maxLines {
            lines.removeFirst(Self.trimChunk)
            trimGeneration += 1
        }
        revision += 1
    }
}
