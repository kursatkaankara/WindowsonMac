import SwiftUI
import WOMCore

/// WINEDEBUG seçici: hazır ayarlar, özel değer ya da üst düzeyden devral.
struct WineDebugField: View {
    @Binding var value: String?
    /// nil değilse "devral" seçeneği bu metinle gösterilir.
    var inheritLabel: String?

    @State private var customMode = false

    private enum Choice: Hashable {
        case inherit
        case preset(String)
        case custom
    }

    private var choice: Binding<Choice> {
        Binding<Choice>(
            get: {
                if customMode { return .custom }
                guard let value else { return inheritLabel != nil ? .inherit : .custom }
                if WineDebugPreset.all.contains(where: { $0.value == value }) { return .preset(value) }
                return .custom
            },
            set: { newValue in
                switch newValue {
                case .inherit:
                    customMode = false
                    value = nil
                case let .preset(preset):
                    customMode = false
                    value = preset
                case .custom:
                    customMode = true
                    if value == nil { value = "" }
                }
            }
        )
    }

    private var isCustom: Bool {
        choice.wrappedValue == .custom
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("WINEDEBUG", selection: choice) {
                if let inheritLabel {
                    Text(inheritLabel).tag(Choice.inherit)
                }
                ForEach(WineDebugPreset.all) { preset in
                    Text("\(preset.title)  ·  \(preset.value)").tag(Choice.preset(preset.value))
                }
                Text("Özel…").tag(Choice.custom)
            }
            if isCustom {
                TextField("ör. fixme-all,+seh,+loaddll", text: Binding(get: { value ?? "" }, set: { value = $0 }))
                    .font(.system(.body, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
            }
            if let detail = presetDetail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if let value, !WineDebugPreset.all.contains(where: { $0.value == value }) {
                customMode = true
            }
        }
    }

    private var presetDetail: String? {
        guard let value else { return nil }
        return WineDebugPreset.all.first(where: { $0.value == value })?.detail
    }
}

/// Anahtar / değer listesi düzenleyici.
struct EnvironmentEditor: View {
    @Binding var variables: [EnvironmentVariable]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach($variables) { $variable in
                HStack(spacing: 6) {
                    TextField("ANAHTAR", text: $variable.key)
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 170)
                    Text("=").foregroundStyle(.secondary)
                    TextField("değer", text: $variable.value)
                        .font(.system(.body, design: .monospaced))
                    Button {
                        let id = variable.id
                        DispatchQueue.main.async {
                            variables.removeAll { $0.id == id }
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Kaldır")
                }
                .textFieldStyle(.roundedBorder)
            }
            Button {
                variables.append(EnvironmentVariable(key: "", value: ""))
            } label: {
                Label("Değişken Ekle", systemImage: "plus.circle")
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Küçük renkli etiket.
struct Badge: View {
    let text: String
    var color: Color = .secondary
    var systemImage: String?

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(text)
        }
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .foregroundStyle(color)
        .background(Capsule().fill(color.opacity(0.14)))
    }
}

/// Bölüm başlığı.
struct SectionHeader<Trailing: View>: View {
    let title: String
    var systemImage: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
                .font(.title3.weight(.semibold))
            Spacer()
            trailing()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
        self.trailing = { EmptyView() }
    }
}

/// Kart görünümü.
struct Card<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }
}

enum Formatters {
    static func duration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.unitsStyle = .short
        return formatter
    }()

    static func relativeDate(_ date: Date) -> String {
        relative.localizedString(for: date, relativeTo: Date())
    }
}

/// Çıkış koduna göre renk / metin.
struct ExitCodeBadge: View {
    let code: Int32

    var body: some View {
        if code == 0 {
            Badge(text: "çıkış 0", color: .green, systemImage: "checkmark.circle")
        } else {
            Badge(text: "çıkış \(code)", color: .red, systemImage: "exclamationmark.triangle")
                .help(hexHelp)
        }
    }

    private var hexHelp: String {
        let unsigned = UInt32(bitPattern: code)
        return "Çıkış kodu \(code) (0x\(String(unsigned, radix: 16, uppercase: true)))"
    }
}
