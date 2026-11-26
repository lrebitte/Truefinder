import SwiftUI

/// "Conectar a servidor…" (⌘K): SMB (Windows/NAS), AFP, NFS, WebDAV, FTP.
/// O macOS pede usuário e senha na janela dele e monta o compartilhamento, que aparece em "Este Mac".
struct ConnectServerView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("recentServers") private var recentRaw = ""
    @State private var address = "smb://"
    @State private var error: String?

    private var recents: [String] { recentRaw.split(separator: "\n").map(String.init) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Conectar a servidor", systemImage: "server.rack").font(.title2.weight(.semibold))
            TextField("Endereço", text: $address, prompt: Text("smb://servidor/pasta"))
                .textFieldStyle(.roundedBorder)
                .onSubmit(connect)
            Text("Exemplos: smb://192.168.0.10/Arquivos (Windows/NAS) · afp://nas.local · nfs://servidor/export · https://webdav.exemplo.com")
                .font(.caption).foregroundStyle(.secondary)
            if !recents.isEmpty {
                Text("Recentes").font(.headline)
                ForEach(recents, id: \.self) { server in
                    HStack {
                        Image(systemName: "server.rack").foregroundStyle(.secondary)
                        Text(server)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { address = server }
                    .onTapGesture(count: 2) { address = server; connect() }
                }
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Spacer()
                Button("Cancelar") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Conectar", action: connect).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func connect() {
        let text = address.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: text), let scheme = url.scheme,
              ["smb", "afp", "nfs", "ftp", "http", "https", "cifs", "vnc"].contains(scheme.lowercased()),
              url.host != nil else {
            error = String(localized: "Endereço inválido. Use, por exemplo, smb://servidor/pasta")
            return
        }
        NSWorkspace.shared.open(url) // o macOS cuida do login e da montagem
        var list = recents.filter { $0 != text }
        list.insert(text, at: 0)
        recentRaw = list.prefix(8).joined(separator: "\n")
        dismiss()
    }
}
