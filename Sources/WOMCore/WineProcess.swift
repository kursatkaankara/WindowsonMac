import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Uzun süre çalışan bir Windows programı. stdout / stderr satır satır
/// yakalanır, isteğe bağlı olarak günlük dosyasına yazılır.
public final class WineProcess {
    public enum Stream: String {
        case stdout, stderr
    }

    public let id = UUID()
    public let launch: WineLaunch
    public let process: Process
    public let logFileURL: URL?

    /// Her tamamlanan satır için çağrılır (arka plan kuyruğunda).
    public var onLine: ((String, Stream) -> Void)?
    /// Süreç bittiğinde çağrılır (arka plan kuyruğunda).
    public var onExit: ((Int32) -> Void)?

    public private(set) var startDate: Date?
    public private(set) var endDate: Date?
    public private(set) var exitCode: Int32?

    private let queue = DispatchQueue(label: "WindowsOnMac.WineProcess")
    private var buffers: [Stream: Data] = [.stdout: Data(), .stderr: Data()]
    private var logHandle: FileHandle?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?

    public init(launch: WineLaunch, logFileURL: URL? = nil) {
        self.launch = launch
        self.process = launch.makeProcess()
        self.logFileURL = logFileURL
    }

    public var isRunning: Bool { process.isRunning }

    public var processIdentifier: Int32 { process.processIdentifier }

    public func start() throws {
        let out = Pipe()
        let err = Pipe()
        stdoutPipe = out
        stderrPipe = err
        process.standardOutput = out
        process.standardError = err

        if let logFileURL {
            try? WOMPaths.ensureDirectory(logFileURL.deletingLastPathComponent())
            FileManager.default.createFile(atPath: logFileURL.path, contents: nil)
            logHandle = try? FileHandle(forWritingTo: logFileURL)
            let header = "# \(launch.commandLine)\n# Başlangıç: \(ISO8601DateFormatter().string(from: Date()))\n"
            logHandle?.write(Data(header.utf8))
        }

        install(handle: out.fileHandleForReading, stream: .stdout)
        install(handle: err.fileHandleForReading, stream: .stderr)

        process.terminationHandler = { [weak self] proc in
            guard let self else { return }
            let status = proc.terminationStatus
            // Kalan çıktının okunması için kısa bir süre tanı (bkz. ProcessRunner notu).
            self.queue.asyncAfter(deadline: .now() + 0.3) {
                self.flush(.stdout)
                self.flush(.stderr)
                self.endDate = Date()
                self.exitCode = status
                let footer = "# Çıkış kodu: \(status)\n"
                self.logHandle?.write(Data(footer.utf8))
                try? self.logHandle?.close()
                self.logHandle = nil
                self.onExit?(status)
            }
        }

        startDate = Date()
        try process.run()
    }

    /// Programı nazikçe sonlandırır (SIGTERM).
    public func terminate() {
        if process.isRunning {
            process.terminate()
        }
    }

    /// Programı zorla sonlandırır (SIGKILL).
    public func forceKill() {
        guard process.isRunning else { return }
        #if canImport(Darwin)
        _ = Darwin.kill(process.processIdentifier, SIGKILL)
        #elseif canImport(Glibc)
        _ = Glibc.kill(process.processIdentifier, SIGKILL)
        #else
        process.terminate()
        #endif
    }

    public func waitUntilExit() {
        process.waitUntilExit()
        // terminationHandler içindeki gecikmeli bitişi de bekle.
        let semaphore = DispatchSemaphore(value: 0)
        queue.asyncAfter(deadline: .now() + 0.35) { semaphore.signal() }
        semaphore.wait()
    }

    private func install(handle: FileHandle, stream: Stream) {
        handle.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self else {
                h.readabilityHandler = nil
                return
            }
            if data.isEmpty {
                h.readabilityHandler = nil
                self.queue.async { self.flush(stream) }
                return
            }
            self.queue.async { self.consume(data, stream: stream) }
        }
    }

    private func consume(_ data: Data, stream: Stream) {
        var buffer = buffers[stream] ?? Data()
        buffer.append(data)
        while let index = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<index)
            buffer.removeSubrange(buffer.startIndex...index)
            emit(lineData, stream: stream)
        }
        buffers[stream] = buffer
    }

    private func flush(_ stream: Stream) {
        guard let buffer = buffers[stream], !buffer.isEmpty else { return }
        buffers[stream] = Data()
        emit(buffer, stream: stream)
    }

    private func emit(_ data: Data, stream: Stream) {
        var line = String(decoding: data, as: UTF8.self)
        if line.hasSuffix("\r") { line.removeLast() }
        if let logHandle {
            logHandle.write(Data((line + "\n").utf8))
        }
        onLine?(line, stream)
    }
}
