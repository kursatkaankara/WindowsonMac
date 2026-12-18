import Foundation

/// "1.2.3", "v1.2.3", "11.23", "10.0_1", "wine-11.23" gibi sürüm dizelerini
/// sayısal parçalarına göre karşılaştırır.
public struct LooseVersion: Comparable, Hashable, CustomStringConvertible {
    public let raw: String
    public let components: [Int]

    public init(_ string: String) {
        raw = string
        var parts: [Int] = []
        var current = ""
        var started = false
        for ch in string {
            if ch.isASCII, ch.isNumber {
                current.append(ch)
                started = true
            } else {
                if !current.isEmpty {
                    parts.append(Int(current) ?? 0)
                    current = ""
                }
                // Sayısal kısım başladıktan sonra gelen ön sürüm etiketlerini
                // ("-beta", "-rc1") yok say: yalnızca ".", "_" ayırıcıdır.
                if started, ch != ".", ch != "_" {
                    break
                }
            }
        }
        if !current.isEmpty {
            parts.append(Int(current) ?? 0)
        }
        components = parts
    }

    public var description: String { raw }

    public var isValid: Bool { !components.isEmpty }

    public static func < (lhs: LooseVersion, rhs: LooseVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let l = index < lhs.components.count ? lhs.components[index] : 0
            let r = index < rhs.components.count ? rhs.components[index] : 0
            if l != r { return l < r }
        }
        return false
    }

    public static func == (lhs: LooseVersion, rhs: LooseVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }

    public func hash(into hasher: inout Hasher) {
        var trimmed = components
        while let last = trimmed.last, last == 0 { trimmed.removeLast() }
        hasher.combine(trimmed)
    }
}
