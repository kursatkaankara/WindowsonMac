import SwiftUI
import WOMCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            VStack(spacing: 0) {
                if let update = model.update {
                    UpdateBanner(update: update)
                }
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $model.showNewBottle) {
            NewBottleSheet()
                .environmentObject(model)
        }
        .sheet(item: $model.runRequest) { request in
            RunFileSheet(request: request)
                .environmentObject(model)
        }
        .alert(item: $model.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("Tamam")))
        }
        .onAppear {
            model.start()
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.selection {
        case let .bottle(id):
            if let bottle = model.bottle(id) {
                BottleDetailView(bottleID: bottle.id)
                    .id(bottle.id)
            } else {
                WelcomeView()
            }
        case .sessions:
            SessionsView()
        case .engines:
            EnginesView()
        case nil:
            WelcomeView()
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject var model: AppModel
    @State private var bottleToDelete: Bottle?

    var body: some View {
        List(selection: $model.selection) {
            Section("Ortamlar") {
                if model.bottles.isEmpty {
                    Text("Henüz ortam yok")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                ForEach(model.bottles) { bottle in
                    BottleSidebarRow(bottle: bottle)
                        .tag(SidebarItem.bottle(bottle.id))
                        .contextMenu {
                            Button("Program Çalıştır…") { model.chooseAndRun(in: bottle) }
                            Button("C: Sürücüsünü Aç") { SystemActions.open(bottle.driveC) }
                            Button("Terminal'de Aç") { model.openTerminal(for: bottle) }
                            Divider()
                            Button("Varsayılan Ortam Yap") { model.setDefaultBottle(bottle) }
                            Button("Tüm Programları Durdur") { model.killAll(in: bottle) }
                            Divider()
                            Button("Sil…", role: .destructive) { bottleToDelete = bottle }
                        }
                }
            }

            Section("Geliştirme") {
                Label {
                    HStack {
                        Text("Çalışanlar ve Günlükler")
                        Spacer()
                        if model.runningCount > 0 {
                            Text("\(model.runningCount)")
                                .font(.caption.monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.accentColor.opacity(0.25)))
                        }
                    }
                } icon: {
                    Image(systemName: "text.alignleft")
                }
                .tag(SidebarItem.sessions)

                Label("Wine Motorları", systemImage: "cpu")
                    .tag(SidebarItem.engines)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button {
                    model.showNewBottle = true
                } label: {
                    Label("Yeni Ortam", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .disabled(model.engines.isEmpty)
                .help(model.engines.isEmpty ? "Önce bir Wine motoru kurun" : "Yeni Windows ortamı oluştur")
                Spacer()
            }
            .padding(10)
        }
        .confirmationDialog(
            "Ortam silinsin mi?",
            isPresented: Binding(get: { bottleToDelete != nil }, set: { if !$0 { bottleToDelete = nil } }),
            presenting: bottleToDelete
        ) { bottle in
            Button("\(bottle.name) ortamını sil", role: .destructive) {
                model.delete(bottle)
            }
        } message: { bottle in
            Text("\"\(bottle.name)\" ortamı ve içine kurulan her şey Çöp Sepeti'ne taşınacak.")
        }
    }
}

struct BottleSidebarRow: View {
    @EnvironmentObject var model: AppModel
    let bottle: Bottle

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "macwindow")
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(bottle.name)
                        .lineLimit(1)
                    if model.settings.defaultBottleID == bottle.id {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                            .help("Varsayılan ortam")
                    }
                }
                Text(bottle.windowsVersion.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if model.isBusy(bottle) {
                ProgressView()
                    .controlSize(.small)
            } else if !model.runningSessions(in: bottle).isEmpty {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                    .help("Çalışan program var")
            }
        }
        .padding(.vertical, 2)
    }
}

struct UpdateBanner: View {
    @EnvironmentObject var model: AppModel
    let update: AppUpdateChecker.Update

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title2)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text("WindowsOnMac \(update.version) yayında")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Kullandığınız sürüm: \(model.appVersion)")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            Button("Sürüm Notları") { SystemActions.open(update.release.htmlURL) }
            Button("İndir") { SystemActions.open(update.downloadURL) }
                .keyboardShortcut(.defaultAction)
            Button {
                model.skip(update)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.white)
            .help("Bu sürümü atla")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.accentColor)
    }
}
