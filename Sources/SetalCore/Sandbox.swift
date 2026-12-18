import Foundation

/// Édition Mac App Store : la même app, signée avec le bac à sable d'Apple.
/// Elle ne touche qu'aux dossiers que l'utilisateur a autorisés, ne lance
/// aucun outil installé par l'utilisateur (docker, brew, psql…) et n'arrête
/// aucun processus.
public enum Sandbox {
    public static let isActive =
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

    /// Dossier contenant le vrai `git` d'Xcode ou des Command Line Tools. Dans
    /// le bac à sable, `/usr/bin/git` passe par `xcrun`, qui refuse de tourner.
    public static let developerBin: String? = {
        let selected = try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")
        let candidates = [selected, "/Library/Developer/CommandLineTools",
                          "/Applications/Xcode.app/Contents/Developer"].compactMap { $0 }
        return candidates.map { $0 + "/usr/bin" }
            .first { FileManager.default.isExecutableFile(atPath: $0 + "/git") }
    }()
}

extension CleanupAction {
    /// La même action sans commande externe, pour le bac à sable, ou `nil` si
    /// elle en dépend. Les commandes d'appoint (`pkill … || true`) sont omises.
    public var withoutCommands: CleanupAction? {
        switch self {
        case .removeContents, .removePaths, .removeDynamic, .trashDynamic:
            return self
        case .shell, .docker, .dropPostgresTestDatabases:
            return nil
        case .sequence(let actions):
            var kept: [CleanupAction] = []
            for action in actions {
                if case .shell(let command) = action, command.hasSuffix("|| true") { continue }
                guard let files = action.withoutCommands else { return nil }
                kept.append(files)
            }
            return kept.isEmpty ? nil : .sequence(kept)
        }
    }
}

extension CleanupItem {
    /// L'élément tel que l'édition Mac App Store peut le traiter, ou `nil`.
    public var sandboxed: CleanupItem? {
        guard availability == nil, let action = action.withoutCommands else { return nil }
        switch probe {
        case .paths, .dynamic, .none: break
        case .shellKB, .docker, .simRuntimes, .postgresTestDatabases: return nil
        }
        return CleanupItem(id: id, title: title, detail: detail, consequence: consequence,
                           category: category, risk: risk, defaultSelected: defaultSelected,
                           availability: nil, probe: probe, action: action)
    }
}

extension Catalog {
    /// Éléments proposés : tous, ou ceux que le bac à sable permet.
    public static func available(sandboxed: Bool = Sandbox.isActive) -> [CleanupItem] {
        sandboxed ? items.compactMap(\.sandboxed) : items
    }
}
