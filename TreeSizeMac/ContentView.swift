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
    @State private var scanStarted = ContinuousClock.now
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
                Label(.scanCancellationPending(pending.count),
                      systemImage: "clock")
                    .foregroundStyle(.secondary).padding(8)
            }
            if let token = request {
                VStack(spacing: 16) {
                    ProgressView()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(spacing: 16) {
                            HStack(spacing: 8) {
                                Text(.scanInProgress).font(.headline)
                                Text(verbatim: elapsedTime(scanStarted.duration(to: .now)))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            let seconds = Int(context.date.timeIntervalSince(lastProgress))
                            if seconds >= 10 {
                                VStack(spacing: 6) {
                                    Text(.scanLastKnownFolder).foregroundStyle(.secondary)
                                    Text(verbatim: scanLocation.current?.path ?? location?.path ?? "")
                                        .textSelection(.enabled).multilineTextAlignment(.center)
                                    Text(.scanSecondsWithoutUpdate(seconds)).foregroundStyle(.orange)
                                    if let operation = diagnostics?.operation {
                                        Text(verbatim: operation).font(.caption.monospaced())
                                    }
                                    Text(.scanLastFolderHint)
                                        .font(.caption)
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                    Button(.commonCancel) {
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
                    Text(.scanWaitingForCancellation).font(.headline)
                    Text(verbatim: cancelledFolder?.path ?? location.path).textSelection(.enabled)
                    Button(.exclusionsManage) { showingExclusions = true }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let location {
                ContentUnavailableView {
                    Label(failure == nil ? .scanCancelled : .scanReadError,
                          systemImage: failure == nil ? "stop.circle" : "exclamationmark.triangle")
                } description: {
                    if let failure { Text(failure) }
                } actions: {
                    Button(.scanRetry) { start(location) }
                }
            } else {
                ContentUnavailableView {
                    Label(.welcomeTitle, systemImage: "internaldrive")
                } description: {
                    Text(.welcomeDescription)
                } actions: {
                    Button(.welcomeChooseFolder, action: choose)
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
            Button(.toolbarExclusions) { showingExclusions = true }
            if let location, request == nil {
                Button(.scanRescan, systemImage: "arrow.clockwise") { start(location) }
                    .keyboardShortcut("r")
            }
            Button(.toolbarChooseFolder, systemImage: "folder", action: choose)
                .keyboardShortcut("o", modifiers: result?.root.children?.isEmpty == false ? [.command, .shift] : .command)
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
        panel.prompt = locale.appString(.scanStart)
        panel.message = locale.appString(.scanPanelMessage)
        if panel.runModal() == .OK, let url = panel.url { start(url) }
    }

    private func elapsedTime(_ duration: Duration) -> String {
        let seconds = duration.components.seconds
        if seconds < 60 { return "\(seconds)s" }
        return "\(seconds / 60)m \(seconds % 60)s"
    }

    private func start(_ url: URL) {
        location = url
        progress = ScanProgress()
        result = nil
        failure = nil
        let token = UUID()
        scanLocation = ScanLocation()
        scanStarted = .now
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
                Text(.summaryCounts(progress.folders, progress.files))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(progress.bytes, format: .byteCount(style: .file, spellsOutZero: false)).font(.title2.bold()).monospacedDigit()
                Text(request == nil && result?.skippedFolders.isEmpty == true ? .summarySpaceUsed : .summaryPartialTotal)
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
            Label(.summaryDuration(elapsed), systemImage: "clock")
            if !scan.failures.isEmpty {
                Button {
                    showingFailures = true
                } label: {
                    Label(.summaryReadErrors(scan.failures.count), systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.link)
                .sheet(isPresented: $showingFailures) {
                    ReadFailuresView(failures: scan.failures)
                        .modifier(PresentationLanguage())
                }
            }
            if !scan.failures.isEmpty || progress.estimates > 0 {
                Text(.summaryEstimatedSizes(progress.estimates))
            }
        }
        .font(.callout).padding(8)
        if !scan.skippedFolders.isEmpty {
            Button {
                showingSkipped = true
            } label: {
                Label(.summarySkippedFolders(scan.skippedFolders.count), systemImage: "folder.badge.minus")
            }
            .buttonStyle(.link)
            .padding(.bottom, 8)
            .popover(isPresented: $showingSkipped) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(.exclusionsSkippedTitle).font(.headline)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(scan.skippedFolders, id: \.self) { url in
                                Text(verbatim: url.path).font(.body.monospaced()).textSelection(.enabled)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                    Text(.exclusionsRescanHint)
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
            ContentUnavailableView(.scanNoItemsIncluded, systemImage: "folder.badge.minus")
        } else {
            ContentUnavailableView(scan.failures.isEmpty ? .scanEmptyFolder : .scanNoReadableItems,
                                   systemImage: "folder")
        }
    }
}

private struct ReadFailuresView: View {
    @Environment(\.dismiss) private var dismiss
    let failures: [ReadFailure]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(.failuresTitle(failures.count)).font(.title2.bold())
            List(failures.indices, id: \.self) { index in
                let failure = failures[index]
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: failure.path).font(.body.monospaced())
                    if let reason = failure.reason {
                        Text(verbatim: reason).foregroundStyle(.secondary)
                    } else {
                        Text(.failuresSizeUnavailable).foregroundStyle(.secondary)
                    }
                }
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
            }
            Button(.commonClose) { dismiss() }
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

    private func showInFinder(_ ids: Set<DiskItem.ID>) {
        guard !ids.isEmpty else { return }
        let urls = navigation.urls(for: ids, under: rootURL)
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    private func sortButton(_ title: LocalizedStringResource, column: ExplorerNavigation.SortColumn, width: CGFloat) -> some View {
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
        .accessibilityValue(active ? Text(navigation.descending ? .explorerDescending : .explorerAscending) : Text(verbatim: ""))
    }

    var body: some View {
        if navigation.hasMarks {
            HStack {
                Image(systemName: "minus.circle").foregroundStyle(.red)
                Text(.simulationEstimate)
                Text(navigation.simulatedBytes, format: .byteCount(style: .file, spellsOutZero: false))
                    .bold().monospacedDigit()
                Spacer()
                Button(.simulationClear) { navigation.clearMarks() }
            }
            .padding(.horizontal, 24).padding(.vertical, 8)
            .background(.red.opacity(0.06))
            .help(.simulationHint)
        }
        HStack {
            Text(.explorerName)
            Spacer()
            sortButton(.explorerFiles, column: .files, width: 88)
                .help(.explorerSortByFiles)
            Text(.explorerShareOfTotal).frame(width: 190)
            sortButton(.explorerSpaceUsed, column: .bytes, width: 105)
                .help(.explorerSortBySpace)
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
                            .accessibilityLabel(row.expanded ? .explorerCollapseFolder : .explorerExpandFolder)
                        } else {
                            Color.clear.frame(width: 18, height: 22)
                        }
                    }
                    .padding(.leading, CGFloat(min(row.depth, 10)) * 16)
                    DiskRow(item: row.item, total: total, marked: navigation.isMarked(row))
                }
                .contentShape(Rectangle())
                .tag(row.id)
            }
            .contextMenu(forSelectionType: DiskItem.ID.self) { ids in
                if !ids.isEmpty {
                    Button(.explorerShowInFinder, systemImage: "folder") {
                        showInFinder(ids)
                    }
                    Divider()
                    let action = navigation.deletionAction(for: ids)
                    if action == .inherited {
                        Button(.simulationInherited) {}.disabled(true)
                    } else {
                        Button(action == .unmark ? .simulationUnmark : .simulationMark,
                               systemImage: action == .unmark ? "arrow.uturn.backward" : "minus.circle") {
                            navigation.apply(action, to: ids)
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .toolbar {
                Button(.explorerShowInFinder, systemImage: "magnifyingglass") {
                    showInFinder(navigation.selection)
                }
                .keyboardShortcut("o")
                .disabled(navigation.selection.isEmpty)
            }
            .focused($focused)
            .onAppear { focused = true }
            .onKeyPress(.rightArrow) {
                navigation.moveRight()
                if let id = navigation.singleSelection { proxy.scrollTo(id) }
                return .handled
            }
            .onKeyPress(.leftArrow) {
                navigation.moveLeft()
                if let id = navigation.singleSelection { proxy.scrollTo(id) }
                return .handled
            }
        }
    }
}

private struct DiskRow: View {
    @Environment(\.locale) private var locale
    let item: DiskItem
    let total: Int64
    let marked: Bool

    var body: some View {
        let fraction = total > 0 ? Double(item.bytes) / Double(total) : 0
        HStack {
            Image(systemName: item.children == nil ? "doc" : "folder.fill")
                .foregroundStyle(marked ? Color.red : (item.children == nil ? Color.secondary : .blue))
                .frame(width: 18)
            Text(verbatim: item.name).strikethrough(marked).lineLimit(1).truncationMode(.middle).help(item.name)
            Spacer()
            Text(item.children == nil ? "—" : item.fileCount.formatted(.number.locale(locale)))
                .frame(width: 88, alignment: .trailing)
            ProgressView(value: fraction).frame(width: 120)
            Text(fraction, format: .percent.precision(.fractionLength(1)))
                .foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
            Group {
                if item.shared {
                    Text(.explorerAlreadyCounted)
                } else {
                    Text(item.bytes, format: .byteCount(style: .file, spellsOutZero: false))
                }
            }
                .frame(width: 105, alignment: .trailing)
                .help(item.shared ? .explorerSharedFileHint : .explorerByteCount(Int(item.bytes)))
        }
        .monospacedDigit().padding(.vertical, 3)
    }
}
