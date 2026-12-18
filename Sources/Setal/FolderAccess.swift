import AppKit
import SetalCore
import SwiftUI

/// Édition Mac App Store : le bac à sable ne laisse Setal lire que les
/// dossiers choisis par l'utilisateur. On lui demande une fois son dossier
/// personnel, et on garde l'autorisation (signet à portée de sécurité).
@MainActor
final class FolderAccess: ObservableObject {
    @Published private(set) var isGranted: Bool
    @Published var error: String?

    private static let bookmarkKey = "homeFolderBookmark"
    private var grantedURL: URL?

    init() {
        isGranted = !Sandbox.isActive
        guard Sandbox.isActive else { return }
        restore()
    }

    private var home: URL { URL(fileURLWithPath: PathGuard.home, isDirectory: true) }

    private func restore() {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return }
        grantedURL = url
        isGranted = url.standardizedFileURL.path == PathGuard.home
        if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope) {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }
    }

    func request() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = home
        panel.message = String(localized: "Choisis ton dossier personnel (\(home.lastPathComponent)) pour que Setal puisse mesurer et nettoyer ses caches.")
        panel.prompt = String(localized: "Autoriser")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.standardizedFileURL.path == PathGuard.home else {
            error = String(localized: "Il faut choisir ton dossier personnel lui-même : \(home.path)")
            return
        }
        guard let data = try? url.bookmarkData(options: .withSecurityScope),
              url.startAccessingSecurityScopedResource() else {
            error = String(localized: "macOS n'a pas accordé l'accès. Réessaie.")
            return
        }
        grantedURL?.stopAccessingSecurityScopedResource()
        grantedURL = url
        UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        error = nil
        isGranted = true
    }
}

struct AccessView: View {
    @ObservedObject var access: FolderAccess

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().frame(width: 96, height: 96)
            Text("Autoriser Setal à lire ton dossier personnel")
                .font(.title2.weight(.semibold))
            Text("Les caches de développement sont rangés dans ton dossier personnel : ~/Library/Developer, ~/.gradle, ~/.npm, ton dossier de code… Le Mac App Store impose de te demander ton accord avant d'y toucher. Setal ne supprime toujours rien sans que tu le demandes, et rien ne quitte ton Mac.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 520)
            Button {
                access.request()
            } label: {
                Label("Choisir mon dossier personnel…", systemImage: "folder.badge.person.crop")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.setalGreen)
            .controlSize(.large)
            if let error = access.error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
        }
        .padding(40)
        .frame(minWidth: 760, minHeight: 600)
    }
}
