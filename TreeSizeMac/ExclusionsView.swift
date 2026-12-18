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
            Text("Exclusões").font(.title2.bold())
            Text("As regras valem para as próximas análises. Uma pasta selecionada diretamente sempre será analisada.")
                .foregroundStyle(.secondary)
            List {
                Section("Regra padrão") {
                    Toggle("Ignorar Library/CloudStorage em qualquer volume", isOn: $skipCloudStorage)
                }
                Section("Pastas por caminho completo") {
                    if paths.isEmpty {
                        Text("Nenhuma pasta adicionada").foregroundStyle(.secondary)
                    }
                    ForEach(paths, id: \.self) { path in
                        HStack {
                            Text(verbatim: path).textSelection(.enabled)
                            Spacer()
                            Button { paths.removeAll { $0 == path } } label: {
                                Label("Remover exclusão", systemImage: "minus.circle")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .help("Remover exclusão")
                        }
                    }
                }
            }
            if let path = suggested?.path, !paths.contains(path) {
                Text("Última pasta conhecida").font(.headline)
                Text(verbatim: path).textSelection(.enabled)
                Button("Adicionar esta pasta às exclusões") { paths.append(path) }
            }
            HStack {
                Button("Adicionar pastas…", action: choose)
                Spacer()
                Button("Concluído") { dismiss() }.keyboardShortcut(.defaultAction)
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
        panel.prompt = locale.appString("Excluir da análise")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !paths.contains(url.path) {
            paths.append(url.path)
        }
    }
}
