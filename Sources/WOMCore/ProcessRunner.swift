import Foundation

/// Kısa süren yardımcı komutları çalıştırır ve çıktısını toplar.
///
/// Not: Wine, `wineserver`'ı arka planda başlatır ve bu süreç çıkış borusunu
/// (pipe) devralabilir. Bu yüzden EOF beklenmez; ana süreç bitince kısa bir
/// süre daha okunur ve sonuç döndürülür.
public enum ProcessRunner {
    public struct Result {
        public var status: Int32
        public var output: String
    }

    public static func run(executable: URL,
                           arguments: [String],
                           environment: [String: String]? = nil,
                           currentDirectory: URL? = nil,
                           onLine: ((String) -> Void)? = nil) async throws -> Result {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let collector = LineCollector(onLine: onLine)
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty {
                h.readabilityHandler = nil
                collector.finish()
            } else {
                collector.append(data)
            }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Result, Error>) in
                process.terminationHandler = { proc in
                    let status = proc.terminationStatus
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) {
                        handle.readabilityHandler = nil
                        collector.finish()
                        continuation.resume(returning: Result(status: status, output: collector.text))
                    }
                }
                do {
                    try process.run()
                } catch {
                    handle.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

/// Gelen veri parçalarını satırlara bölen, iş parçacığı güvenli yardımcı.
final class LineCollector {
    private let lock = NSLock()
    private var buffer = Data()
    private var lines: [String] = []
    private var finished = false
    private let onLine: ((String) -> Void)?

    init(onLine: ((String) -> Void)?) {
        self.onLine = onLine
    }

    func append(_ data: Data) {
        var emitted: [String] = []
        lock.lock()
        guard !finished else { lock.unlock(); return }
        buffer.append(data)
        while let index = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<index)
            buffer.removeSubrange(buffer.startIndex...index)
            let line = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            lines.append(line)
            emitted.append(line)
        }
        lock.unlock()
        if let onLine { emitted.forEach(onLine) }
    }

    func finish() {
        var emitted: String? = nil
        lock.lock()
        if !finished {
            finished = true
            if !buffer.isEmpty {
                let line = String(decoding: buffer, as: UTF8.self)
                buffer.removeAll()
                lines.append(line)
                emitted = line
            }
        }
        lock.unlock()
        if let emitted, let onLine { onLine(emitted) }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}
