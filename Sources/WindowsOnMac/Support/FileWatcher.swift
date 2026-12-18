import Foundation

/// Bir dosyanın değişmesini (yeniden derlenmesini) izler.
///
/// Derleyiciler çıktıyı çoğu zaman silip yeniden yazdığı için dosya sistemi
/// olayları yerine değiştirilme tarihi + boyut saniyede bir yoklanır ve dosya
/// iki yoklama boyunca sabit kaldığında (yazma bittiğinde) bildirim yapılır.
final class FileWatcher {
    private struct Signature: Equatable {
        let modified: Date
        let size: Int64
    }

    let url: URL
    private let onChange: () -> Void
    private var timer: Timer?
    private var lastSignature: Signature?
    private var candidate: Signature?
    private var stableTicks = 0

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    deinit {
        timer?.invalidate()
    }

    func start() {
        lastSignature = signature()
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func signature() -> Signature? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attributes[.modificationDate] as? Date else {
            return nil
        }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        return Signature(modified: modified, size: size)
    }

    private func poll() {
        guard let current = signature() else {
            // Dosya geçici olarak yok (yeniden yazılıyor olabilir).
            candidate = nil
            stableTicks = 0
            return
        }
        if current == lastSignature {
            candidate = nil
            stableTicks = 0
            return
        }
        if current == candidate {
            stableTicks += 1
        } else {
            candidate = current
            stableTicks = 0
        }
        if stableTicks >= 1 {
            lastSignature = current
            candidate = nil
            stableTicks = 0
            onChange()
        }
    }
}
