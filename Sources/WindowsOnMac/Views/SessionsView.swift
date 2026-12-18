import AppKit
import SwiftUI
import WOMCore

/// Çalışan / biten programlar ve canlı günlük konsolu.
struct SessionsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.sessions.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Henüz çalıştırılan program yok")
                    .font(.title3)
                Text("Bir ortamda program çalıştırdığınızda çıktısı (stdout / stderr), Wine günlükleri ve çıkış kodu burada canlı görünür.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Çalışanlar ve Günlükler")
        } else {
            HSplitView {
                sessionList
                    .frame(minWidth: 220, idealWidth: 260, maxWidth: 360)
                Group {
                    if let session = selectedSession {
                        LogConsoleView(session: session)
                            .id(session.id)
                    } else {
                        Text("Bir oturum seçin").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("Çalışanlar ve Günlükler")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.removeFinishedSessions()
                    } label: {
                        Label("Bitenleri Temizle", systemImage: "trash")
                    }
                    .help("Biten oturumları listeden kaldır (günlük dosyaları silinmez)")
                    .disabled(!model.sessions.contains { !$0.isRunning })
                }
            }
        }
    }

    private var selectedSession: RunSession? {
        if let id = model.selectedSessionID, let session = model.sessions.first(where: { $0.id == id }) {
            return session
        }
        return model.sessions.first
    }

    private var sessionList: some View {
        List(selection: $model.selectedSessionID) {
            ForEach(model.sessions) { session in
                SessionListRow(session: session)
                    .tag(session.id)
                    .contextMenu {
                        if session.isRunning {
                            Button("Durdur") { model.stop(session) }
                        }
                        if let url = session.logFileURL {
                            Button("Günlük Dosyasını Finder'da Göster") { SystemActions.revealInFinder(url) }
                        }
                        Button("Komut Satırını Kopyala") { SystemActions.copyToPasteboard(session.commandLine) }
                    }
            }
        }
        .listStyle(.inset)
    }
}

struct SessionListRow: View {
    @ObservedObject var session: RunSession

    var body: some View {
        HStack(spacing: 8) {
            statusIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title)
                    .lineLimit(1)
                Text("\(session.bottleName) · \(session.startDate.formatted(date: .omitted, time: .standard))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let code = session.exitCode {
                Text("\(code)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(code == 0 ? Color.green : Color.red)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if session.isRunning {
            ProgressView().controlSize(.small)
        } else if session.exitCode == 0 {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}

struct LogConsoleView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: RunSession
    @State private var filter = ""
    @State private var errorsOnly = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            LogTextView(session: session, revision: session.revision, filter: filter, errorsOnly: errorsOnly)
            Divider()
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(.headline)
                Text(session.commandLine)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            if session.isRunning {
                Button(role: .destructive) {
                    model.stop(session)
                } label: {
                    Label("Durdur", systemImage: "stop.fill")
                }
            } else if let programID = session.programID,
                      let bottle = model.bottle(session.bottleID),
                      let program = bottle.programs.first(where: { $0.id == programID }) {
                Button {
                    model.run(program, in: bottle.id)
                } label: {
                    Label("Yeniden Çalıştır", systemImage: "arrow.clockwise")
                }
            }
        }
        .padding(10)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .foregroundStyle(.secondary)
            TextField("Süz (ör. err:)", text: $filter)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 120, maxWidth: 240)
                .help("Satırlarda geçen metne göre süzer: err:, exception, bir DLL adı…")
            Toggle("Yalnızca hatalar", isOn: $errorsOnly)
                .toggleStyle(.checkbox)
                .fixedSize()
                .help("Yalnızca Wine hata/uyarı satırlarını (err:, warn:, istisnalar) gösterir")
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text("\(session.statusText) · \(Formatters.duration(session.duration)) · \(session.lines.count) satır")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(session.exitCode.map { $0 == 0 ? Color.green : Color.red } ?? Color.secondary)
            }
            Menu {
                Button("Tümünü Kopyala") { SystemActions.copyToPasteboard(session.allText) }
                Button("Farklı Kaydet…") {
                    SystemActions.saveText(session.allText, suggestedName: "\(WOMPaths.slug(session.title)).log")
                }
                if let url = session.logFileURL {
                    Button("Günlük Dosyasını Finder'da Göster") { SystemActions.revealInFinder(url) }
                }
                Button("Komut Satırını Kopyala") { SystemActions.copyToPasteboard(session.commandLine) }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(8)
    }
}

/// Büyük günlükleri akıcı göstermek için NSTextView tabanlı görünüm.
struct LogTextView: NSViewRepresentable {
    let session: RunSession
    /// Değiştiğinde SwiftUI görünümü günceller.
    let revision: Int
    let filter: String
    let errorsOnly: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = true
            textView.usesFindBar = true
            textView.isIncrementalSearchingEnabled = true
            textView.font = Coordinator.font
            textView.backgroundColor = .textBackgroundColor
            textView.textContainerInset = NSSize(width: 8, height: 8)
            context.coordinator.textView = textView
        }
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.render(session: session, filter: filter, errorsOnly: errorsOnly)
    }

    final class Coordinator {
        static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

        weak var textView: NSTextView?
        private var sessionID: UUID?
        private var renderedCount = 0
        private var renderedGeneration = -1
        private var renderedFilter = ""
        private var renderedErrorsOnly = false

        func render(session: RunSession, filter: String, errorsOnly: Bool) {
            guard let textView, let storage = textView.textStorage else { return }
            let lines = session.lines
            let needsReset = sessionID != session.id
                || renderedGeneration != session.trimGeneration
                || renderedFilter != filter
                || renderedErrorsOnly != errorsOnly
                || renderedCount > lines.count
            if needsReset {
                storage.setAttributedString(NSAttributedString())
                renderedCount = 0
                sessionID = session.id
                renderedGeneration = session.trimGeneration
                renderedFilter = filter
                renderedErrorsOnly = errorsOnly
            }
            guard renderedCount < lines.count else { return }

            let wasAtBottom = needsReset || isScrolledToBottom(textView)
            let needle = filter.trimmingCharacters(in: .whitespaces).lowercased()
            let chunk = NSMutableAttributedString()
            for line in lines[renderedCount...] {
                if !needle.isEmpty && !line.text.lowercased().contains(needle) { continue }
                let style = Self.style(for: line)
                if errorsOnly && !style.isProblem { continue }
                chunk.append(NSAttributedString(string: line.text + "\n", attributes: [
                    .font: Self.font,
                    .foregroundColor: style.color,
                ]))
            }
            renderedCount = lines.count
            if chunk.length > 0 {
                storage.beginEditing()
                storage.append(chunk)
                storage.endEditing()
                if wasAtBottom {
                    textView.scrollToEndOfDocument(nil)
                }
            }
        }

        private func isScrolledToBottom(_ textView: NSTextView) -> Bool {
            guard let scrollView = textView.enclosingScrollView else { return true }
            let visible = scrollView.contentView.bounds
            return visible.maxY >= textView.bounds.height - 40
        }

        private static func style(for line: LogLine) -> (color: NSColor, isProblem: Bool) {
            let text = line.text
            if text.hasPrefix("$ ") || text.hasPrefix("⟳") {
                return (.systemBlue, false)
            }
            if text.contains(":err:") || text.hasPrefix("err:") || text.contains("Unhandled exception") || text.contains("Unhandled page fault") {
                return (.systemRed, true)
            }
            if text.contains(":warn:") || text.hasPrefix("warn:") {
                return (.systemOrange, true)
            }
            if text.contains(":fixme:") || text.hasPrefix("fixme:") {
                return (.tertiaryLabelColor, false)
            }
            if text.contains(":trace:") || text.contains("Call ") || text.contains("Ret  ") {
                return (.secondaryLabelColor, false)
            }
            return (.labelColor, false)
        }
    }
}
