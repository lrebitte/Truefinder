import SwiftUI

/// Janela "Sobre o Truefinder".
struct AboutView: View {
    @ObservedObject private var updater = Updater.shared

    private let developerName = "Leonardo Rebitte"
    private let developerEmail = "leonardo@rebitte.com"
    private let linkedIn = URL(string: "https://www.linkedin.com/in/rebitte/")!
    private let site = URL(string: "https://truefinder.app")!

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = info?["CFBundleVersion"] as? String ?? ""
        return b.isEmpty ? String(localized: "Versão \(v)") : String(localized: "Versão \(v) (\(b))")
    }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 96, height: 96)
                Text(verbatim: "Truefinder").font(.system(size: 26, weight: .bold))
                Text(version).font(.system(size: 12)).foregroundStyle(.secondary)
                Text("Gerenciador de arquivos para macOS no estilo do Windows Explorer.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Link(destination: site) { Text(verbatim: "truefinder.app") }.font(.system(size: 12))
            }

            // Desenvolvedor
            HStack(spacing: 14) {
                DeveloperPhoto()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Desenvolvido por").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(developerName).font(.system(size: 15, weight: .semibold))
                    Link(destination: URL(string: "mailto:\(developerEmail)")!) {
                        Label(developerEmail, systemImage: "envelope")
                    }
                    .font(.system(size: 12))
                    Link(destination: linkedIn) {
                        Label { Text(verbatim: "linkedin.com/in/rebitte") } icon: { Image(systemName: "person.crop.square") }
                    }
                    .font(.system(size: 12))
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))

            HStack {
                Button("Verificar atualizações…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                Spacer()
                Text(verbatim: "© \(Calendar.current.component(.year, from: Date())) \(developerName)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

/// Foto do desenvolvedor do Truefinder (fixa, embutida no app como "DeveloperPhoto").
private struct DeveloperPhoto: View {
    var body: some View {
        Group {
            if let image = NSImage(named: "DeveloperPhoto") {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color.accentColor, Color.accentColor.opacity(0.6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(verbatim: "LR").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
    }
}

/// Menu Truefinder → "Sobre o Truefinder" abre a janela acima.
struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Sobre o Truefinder") { openWindow(id: "about") }
        }
    }
}
