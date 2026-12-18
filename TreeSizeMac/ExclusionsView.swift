import AppKit
import SwiftUI

struct ExclusionsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Binding var skipCloudStorage: Bool
    @Binding var paths: [String]
    let suggested: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(.exclusionsTitle).font(.title2.bold())
            Text(.exclusionsDescription)
                .foregroundStyle(.secondary)
            List {
                Section(.exclusionsDefaultRule) {
                    Toggle(.exclusionsSkipCloudStorage, isOn: $skipCloudStorage)
                }
                Section(.exclusionsCustomFolders) {
                    if paths.isEmpty {
                        Text(.exclusionsEmpty).foregroundStyle(.secondary)
                    }
                    ForEach(paths, id: \.self) { path in
                        HStack {
                            Text(verbatim: path).textSelection(.enabled)
                            Spacer()
                            Button { paths.removeAll { $0 == path } } label: {
                                Label(.exclusionsRemove, systemImage: "minus.circle")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .help(.exclusionsRemove)
                        }
                    }
                }
            }
            if let path = suggested?.path, !paths.contains(path) {
                Text(.scanLastKnownFolder).font(.headline)
                Text(verbatim: path).textSelection(.enabled)
                Button(.exclusionsAddLastFolder) { paths.append(path) }
            }
            HStack {
                Button(.exclusionsAddFolders, action: choose)
                Spacer()
                Button(.commonDone) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580, height: 440)
        .onExitCommand { dismiss() }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = locale.appString(.exclusionsPanelAction)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !paths.contains(url.path) {
            paths.append(url.path)
        }
    }
}
