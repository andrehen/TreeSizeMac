import AppKit
import SwiftUI

struct ContentView: View {
    @Environment(\.locale) private var locale
    @State private var location: URL?
    @State private var request: UUID?
    @State private var progress = ScanProgress()
    @State private var result: ScanResult?
    @State private var failure: String?
    @AppStorage("skipCloudStorage") private var skipCloudStorage = true
    @State private var paths = UserDefaults.standard.stringArray(forKey: "excludedFolders") ?? []
    @State private var showingExclusions = false
    @State private var scanLocation = ScanLocation()
    @State private var diagnostics: ScanDiagnostics?
    @State private var pending: Set<UUID> = []
    @State private var cancelledFolder: URL?
    @State private var activeWorker: UUID?
    @State private var lastProgress = Date.now
    @State private var showingSkipped = false
    @State private var showingFailures = false

    var body: some View {
        VStack(spacing: 0) {
            if let location {
                summary(location)
                Divider()
            }
            if !pending.isEmpty {
                Label("Cancelamento solicitado. Leituras ainda em andamento: \(pending.count)",
                      systemImage: "clock")
                    .foregroundStyle(.secondary).padding(8)
            }
            if let token = request {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Analisando arquivos…").font(.headline)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = Int(context.date.timeIntervalSince(lastProgress))
                        if seconds >= 10 {
                            VStack(spacing: 6) {
                                Text("Última pasta conhecida").foregroundStyle(.secondary)
                                Text(verbatim: scanLocation.current?.path ?? location?.path ?? "")
                                    .textSelection(.enabled).multilineTextAlignment(.center)
                                Text("Sem atualização há \(seconds) s").foregroundStyle(.orange)
                                if let operation = diagnostics?.operation {
                                    Text(verbatim: operation).font(.caption.monospaced())
                                }
                                Text("A pasta exibida pode ser apenas a última que respondeu.")
                                    .font(.caption)
                            }
                            .padding(.horizontal)
                        }
                    }
                    Button("Cancelar") {
                        cancelledFolder = scanLocation.current
                        if activeWorker == token { pending.insert(token) }
                        request = nil
                    }
                    .keyboardShortcut(.cancelAction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result, let location {
                explorer(result, at: location)
            } else if let location, !pending.isEmpty && failure == nil {
                VStack(spacing: 14) {
                    Text("Aguardando o fim da leitura…").font(.headline)
                    Text(verbatim: cancelledFolder?.path ?? location.path).textSelection(.enabled)
                    Button("Gerenciar exclusões…") { showingExclusions = true }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let location {
                ContentUnavailableView {
                    Label(failure == nil ? "Análise cancelada" : "Falha na leitura",
                          systemImage: failure == nil ? "stop.circle" : "exclamationmark.triangle")
                } description: {
                    if let failure { Text(failure) }
                } actions: {
                    Button("Tentar novamente") { start(location) }
                }
            } else {
                ContentUnavailableView {
                    Label("Uso do disco", systemImage: "internaldrive")
                } description: {
                    Text("Escolha uma pasta ou unidade para descobrir o que ocupa mais espaço.")
                } actions: {
                    Button("Escolher pasta ou unidade…", action: choose)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .frame(minWidth: 660, minHeight: 420)
        .onChange(of: paths) { _, value in
            UserDefaults.standard.set(value, forKey: "excludedFolders")
        }
        .sheet(isPresented: $showingExclusions) {
            let current = cancelledFolder ?? scanLocation.current
            ExclusionsView(skipCloudStorage: $skipCloudStorage, paths: $paths,
                           suggested: result == nil && current?.path != location?.path ? current : nil)
                .modifier(PresentationLanguage())
        }
        .toolbar {
            Button("Exclusões…") { showingExclusions = true }
            if let location, request == nil {
                Button("Analisar novamente", systemImage: "arrow.clockwise") { start(location) }
                    .keyboardShortcut("r")
            }
            Button("Escolher pasta ou unidade", systemImage: "folder", action: choose)
                .keyboardShortcut("o")
                .disabled(request != nil)
        }
        .task(id: request) {
            guard let token = request, let location, !Task.isCancelled else { return }
            activeWorker = token
            let update: @MainActor @Sendable (ScanProgress) -> Void = { value in
                if request == token {
                    progress = value
                    lastProgress = .now
                }
            }
            let diagnostics = ScanDiagnostics.start(location, id: token)
            self.diagnostics = diagnostics
            let tracker = scanLocation
            let exclusions = ScanExclusions(skipCloudStorage: skipCloudStorage, paths: paths)
            let worker = Task.detached(priority: .userInitiated) {
                do {
                    let result = try DiskScanner.scan(
                        location, exclusions: exclusions, location: tracker, diagnostics: diagnostics
                    ) { value in
                        Task { @MainActor in update(value) }
                    }
                    diagnostics?.finish("completed")
                    return result
                } catch {
                    diagnostics?.finish(error is CancellationError ? "cancelled" : "failed \(error)")
                    throw error
                }
            }
            let outcome = await withTaskCancellationHandler {
                await worker.result
            } onCancel: {
                diagnostics?.cancelRequested()
                worker.cancel()
            }
            if activeWorker == token { activeWorker = nil }
            pending.remove(token)
            guard request == token, !Task.isCancelled else { return }
            request = nil
            switch outcome {
            case .success(let scan):
                result = scan
                progress = scan.totals
            case .failure(let error):
                failure = error.localizedDescription
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = locale.appString("Analisar")
        panel.message = locale.appString("Selecione uma pasta ou unidade")
        if panel.runModal() == .OK, let url = panel.url { start(url) }
    }

    private func start(_ url: URL) {
        location = url
        progress = ScanProgress()
        result = nil
        failure = nil
        let token = UUID()
        scanLocation = ScanLocation()
        lastProgress = .now
        cancelledFolder = nil
        diagnostics = nil
        request = token
    }

    private func summary(_ url: URL) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "folder.fill").font(.largeTitle).foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 4) {
                Text(url.path).font(.headline).lineLimit(1).truncationMode(.middle)
                Text("Pastas: \(progress.folders) · Arquivos: \(progress.files)")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(progress.bytes, format: .byteCount(style: .file, spellsOutZero: false)).font(.title2.bold()).monospacedDigit()
                Text(request == nil && result?.skippedFolders.isEmpty == true ? "Espaço ocupado" : "Total parcial")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
    }

    @ViewBuilder private func explorer(_ scan: ScanResult, at rootURL: URL) -> some View {
        let elapsed = scan.duration < .milliseconds(1) ? "< 1 ms" : scan.duration.formatted(
            .units(allowed: [.hours, .minutes, .seconds, .milliseconds], width: .abbreviated, maximumUnitCount: 2).locale(locale)
        )
        HStack(spacing: 16) {
            Label("Tempo de leitura: \(elapsed)", systemImage: "clock")
            if !scan.failures.isEmpty {
                Button {
                    showingFailures = true
                } label: {
                    Label("Falhas de leitura: \(scan.failures.count)", systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.link)
                .sheet(isPresented: $showingFailures) {
                    ReadFailuresView(failures: scan.failures)
                        .modifier(PresentationLanguage())
                }
            }
            if !scan.failures.isEmpty || progress.estimates > 0 {
                Text("Tamanhos estimados: \(progress.estimates)")
            }
        }
        .font(.callout).padding(8)
        if !scan.skippedFolders.isEmpty {
            Button {
                showingSkipped = true
            } label: {
                Label("Pastas ignoradas: \(scan.skippedFolders.count)", systemImage: "folder.badge.minus")
            }
            .buttonStyle(.link)
            .padding(.bottom, 8)
            .popover(isPresented: $showingSkipped) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Pastas excluídas do total").font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(scan.skippedFolders, id: \.self) { url in
                                Text(verbatim: url.path).font(.body.monospaced()).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                    Text("Para incluir essas pastas, ajuste as exclusões e analise novamente.")
                }
                .padding()
                .frame(width: 420)
                .modifier(PresentationLanguage())
            }
        }
        if let children = scan.root.children, !children.isEmpty {
            ExplorerList(items: children, total: scan.root.bytes, rootURL: rootURL)
                .id(scan.root.id)
        } else if !scan.skippedFolders.isEmpty {
            ContentUnavailableView("Nenhum item incluído na análise", systemImage: "folder.badge.minus")
        } else {
            ContentUnavailableView(scan.failures.isEmpty ? "Pasta vazia" : "Nenhum item legível",
                                   systemImage: "folder")
        }
    }
}

private struct ReadFailuresView: View {
    @Environment(\.dismiss) private var dismiss
    let failures: [ReadFailure]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Falhas de leitura (\(failures.count))").font(.title2.bold())
            List(failures.indices, id: \.self) { index in
                let failure = failures[index]
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: failure.path).font(.body.monospaced())
                    if let reason = failure.reason {
                        Text(verbatim: reason).foregroundStyle(.secondary)
                    } else {
                        Text("Tamanho indisponível.").foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
            }
            Button("Fechar") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .frame(width: 600, height: 390)
        .onExitCommand { dismiss() }
    }
}

private struct ExplorerList: View {
    @State private var navigation: ExplorerNavigation
    @FocusState private var focused: Bool
    let total: Int64
    let rootURL: URL

    init(items: [DiskItem], total: Int64, rootURL: URL) {
        self.rootURL = rootURL
        _navigation = State(initialValue: ExplorerNavigation(items: items))
        self.total = total
    }

    private func sortButton(_ title: LocalizedStringKey, column: ExplorerNavigation.SortColumn, width: CGFloat) -> some View {
        let active = navigation.column == column
        return Button {
            navigation.sort(by: column)
            focused = true
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if active {
                    Image(systemName: navigation.descending ? "arrow.down" : "arrow.up")
                }
            }
            .frame(width: width, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(active ? (navigation.descending ? "Decrescente" : "Crescente") : "")
    }

    var body: some View {
        HStack {
            Text("Nome")
            Spacer()
            sortButton("Arquivos", column: .files, width: 88)
                .help("Ordenar pelo total de arquivos na pasta e em todas as subpastas")
            Text("Fração do total").frame(width: 190)
            sortButton("Ocupado", column: .bytes, width: 105)
                .help("Ordenar pelo espaço ocupado")
        }
        .font(.subheadline.bold()).foregroundStyle(.secondary)
        .padding(.horizontal, 24).padding(.vertical, 8)

        ScrollViewReader { proxy in
            List(navigation.rows, selection: $navigation.selection) { row in
                HStack(spacing: 4) {
                    Group {
                        if row.expandable {
                            Button {
                                navigation.toggle(row.id)
                                focused = true
                            } label: {
                                Image(systemName: row.expanded ? "chevron.down" : "chevron.right")
                                    .font(.caption.bold())
                                    .frame(width: 18, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusable(false)
                            .accessibilityLabel(row.expanded ? "Recolher pasta" : "Expandir pasta")
                        } else {
                            Color.clear.frame(width: 18, height: 22)
                        }
                    }
                    .padding(.leading, CGFloat(min(row.depth, 10)) * 16)
                    DiskRow(item: row.item, total: total)
                }
                .contentShape(Rectangle())
                .tag(row.id)
                .contextMenu {
                    Button("Mostrar no Finder", systemImage: "folder") {
                        guard let url = navigation.url(for: row.id, under: rootURL) else { return }
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .focused($focused)
            .onAppear { focused = true }
            .onKeyPress(.rightArrow) {
                navigation.moveRight()
                if let id = navigation.selection { proxy.scrollTo(id) }
                return .handled
            }
            .onKeyPress(.leftArrow) {
                navigation.moveLeft()
                if let id = navigation.selection { proxy.scrollTo(id) }
                return .handled
            }
        }
    }
}

private struct DiskRow: View {
    @Environment(\.locale) private var locale
    let item: DiskItem
    let total: Int64

    var body: some View {
        let fraction = total > 0 ? Double(item.bytes) / Double(total) : 0
        HStack {
            Image(systemName: item.children == nil ? "doc" : "folder.fill")
                .foregroundStyle(item.children == nil ? Color.secondary : .blue)
                .frame(width: 18)
            Text(verbatim: item.name).lineLimit(1).truncationMode(.middle).help(item.name)
            Spacer()
            Text(item.children == nil ? "—" : item.fileCount.formatted(.number.locale(locale)))
                .frame(width: 88, alignment: .trailing)
            ProgressView(value: fraction).frame(width: 120)
            Text(fraction, format: .percent.precision(.fractionLength(1)))
                .foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
            Group {
                if item.shared {
                    Text("Já contado")
                } else {
                    Text(item.bytes, format: .byteCount(style: .file, spellsOutZero: false))
                }
            }
                .frame(width: 105, alignment: .trailing)
                .help(item.shared ? "Outro link para este arquivo já foi contado." : "\(item.bytes) bytes")
        }
        .monospacedDigit().padding(.vertical, 3)
    }
}
