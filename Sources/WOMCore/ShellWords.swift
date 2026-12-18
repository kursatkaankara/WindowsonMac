import Foundation

/// Komut satırı argümanlarını kabuk benzeri kurallarla böler / birleştirir.
///
/// Desteklenenler: boşlukla ayırma, "çift tırnak", 'tek tırnak' ve `\` kaçış karakteri
/// (yalnızca boşluk / tırnak / `\` önünde; Windows yolları bozulmaz).
public enum ShellWords {
    public static func split(_ input: String) -> [String] {
        // Windows yolları (C:\Temp\a.txt) sık kullanıldığı için `\` yalnızca
        // boşluk, tırnak ya da başka bir `\` önündeyse kaçış karakteridir;
        // diğer durumlarda olduğu gibi korunur.
        let chars = Array(input)
        var result: [String] = []
        var current = ""
        var inWord = false
        var quote: Character? = nil
        var index = 0

        while index < chars.count {
            let ch = chars[index]
            let next: Character? = index + 1 < chars.count ? chars[index + 1] : nil
            if let q = quote {
                if ch == q {
                    quote = nil
                } else if ch == "\\", q == "\"", let next, next == "\"" || next == "\\" {
                    current.append(next)
                    index += 1
                } else {
                    current.append(ch)
                }
                index += 1
                continue
            }
            switch ch {
            case "\\":
                inWord = true
                if let next, next == " " || next == "\t" || next == "\"" || next == "'" || next == "\\" {
                    current.append(next)
                    index += 1
                } else {
                    current.append(ch)
                }
            case "\"", "'":
                quote = ch
                inWord = true
            case " ", "\t", "\n", "\r":
                if inWord {
                    result.append(current)
                    current = ""
                    inWord = false
                }
            default:
                current.append(ch)
                inWord = true
            }
            index += 1
        }
        if inWord || quote != nil {
            result.append(current)
        }
        return result
    }

    /// Argümanları, `split` ile geri ayrıştırılabilecek tek bir dizeye çevirir.
    public static func join(_ arguments: [String]) -> String {
        arguments.map(quote).joined(separator: " ")
    }

    public static func quote(_ argument: String) -> String {
        if argument.isEmpty { return "\"\"" }
        let special = CharacterSet(charactersIn: " \t\n\r\"'\\$`")
        if argument.rangeOfCharacter(from: special) == nil {
            return argument
        }
        var escaped = "\""
        for ch in argument {
            if ch == "\"" || ch == "\\" {
                escaped.append("\\")
            }
            escaped.append(ch)
        }
        escaped.append("\"")
        return escaped
    }

    /// POSIX kabuğu (`sh`/`zsh`) için güvenli tek tırnaklı biçim.
    public static func posixQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
