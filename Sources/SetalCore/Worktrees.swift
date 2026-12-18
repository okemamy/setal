import Foundation

/// Un worktree git secondaire (`git worktree add`), jamais le dossier principal
/// du dépôt.
public struct Worktree: Identifiable, Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        /// Branche intégrée à une branche principale (`develop`, `origin/main`…),
        /// aucun changement local.
        case merged(into: String)
        /// Branche gardée par git : retirer le dossier ne perd aucun commit.
        case unmerged
        /// Changements non commités ou fichiers non suivis : git refuse de le retirer.
        case dirty(Int)
        /// Verrouillé (`git worktree lock`).
        case locked
    }

    public let path: String
    /// Dossier principal du dépôt, d'où lancer `git worktree remove`.
    public let repository: String
    public let branch: String?
    public let head: String
    public let status: Status
    public let lastActivity: Date

    /// Coché par défaut : fusionné, propre, et intouché depuis 24 h (une autre
    /// session y travaille peut-être encore).
    public func isFinished(now: Date = Date()) -> Bool {
        isMerged && lastActivity < now.addingTimeInterval(-86_400)
    }

    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }
    public var repositoryName: String { (repository as NSString).lastPathComponent }

    public var isMerged: Bool {
        if case .merged = status { return true }
        return false
    }

    public var isRemovable: Bool {
        switch status {
        case .merged, .unmerged: true
        case .dirty, .locked: false
        }
    }
}

public enum Worktrees {
    /// Branches d'intégration : jamais supprimées, et un worktree qui les a
    /// extraites n'est pas « terminé ».
    public static let baseBranches = ["main", "master", "develop", "development", "trunk"]

    struct Entry: Equatable {
        var path: String
        var head = ""
        var branch: String?
        var locked = false
        var prunable = false
        var bare = false
    }

    /// Analyse `git worktree list --porcelain`. La première entrée est le
    /// dossier principal du dépôt.
    static func parsePorcelain(_ output: String) -> [Entry] {
        var entries: [Entry] = []
        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("worktree ") {
                entries.append(Entry(path: String(line.dropFirst("worktree ".count))))
            } else if entries.isEmpty {
                continue
            } else if line.hasPrefix("HEAD ") {
                entries[entries.count - 1].head = String(line.dropFirst("HEAD ".count))
            } else if line.hasPrefix("branch ") {
                let ref = line.dropFirst("branch ".count)
                entries[entries.count - 1].branch = ref.hasPrefix("refs/heads/")
                    ? String(ref.dropFirst("refs/heads/".count)) : String(ref)
            } else if line == "locked" || line.hasPrefix("locked ") {
                entries[entries.count - 1].locked = true
            } else if line == "prunable" || line.hasPrefix("prunable ") {
                entries[entries.count - 1].prunable = true
            } else if line == "bare" {
                entries[entries.count - 1].bare = true
            }
        }
        return entries
    }

    /// Dépôts git sous `root` : dossiers contenant `.git`. Un worktree (`.git`
    /// fichier) renvoie à son dépôt principal, même rangé ailleurs.
    public static func repositories(under root: String, maxDepth: Int = 6) -> [String] {
        var found = Set<String>()
        visit(URL(fileURLWithPath: PathGuard.expand(root)).standardizedFileURL, depth: 0,
              maxDepth: maxDepth, into: &found)
        return found.sorted()
    }

    private static func visit(_ directory: URL, depth: Int, maxDepth: Int, into found: inout Set<String>) {
        let git = directory.appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: git.path, isDirectory: &isDirectory) {
            if isDirectory.boolValue {
                found.insert(canonical(directory.path))
            } else if let main = mainRepository(gitFile: git) {
                found.insert(main)
            }
            // Un dépôt liste lui-même ses worktrees : inutile de descendre.
            return
        }
        guard depth < maxDepth,
              let children = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return }
        for child in children {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            let name = child.lastPathComponent
            guard values?.isDirectory == true, values?.isSymbolicLink != true,
                  !name.hasPrefix("."), !ProjectScanner.skipped.contains(name),
                  !ProjectScanner.artifactNames.contains(name) else { continue }
            visit(child, depth: depth + 1, maxDepth: maxDepth, into: &found)
        }
    }

    /// `gitdir: /chemin/depot/.git/worktrees/nom` → `/chemin/depot`. Les
    /// sous-modules (`.git/modules/…`) ne sont pas des worktrees.
    static func mainRepository(gitFile: URL) -> String? {
        guard let text = try? String(contentsOf: gitFile, encoding: .utf8) else { return nil }
        return mainRepository(gitdirLine: text, relativeTo: gitFile.deletingLastPathComponent().path)
    }

    static func mainRepository(gitdirLine text: String, relativeTo directory: String) -> String? {
        guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir: ") }) else { return nil }
        var gitdir = String(line.dropFirst("gitdir: ".count)).trimmingCharacters(in: .whitespaces)
        if !gitdir.hasPrefix("/") { gitdir = (directory as NSString).appendingPathComponent(gitdir) }
        let standardized = URL(fileURLWithPath: gitdir).standardizedFileURL.path
        guard let range = standardized.range(of: "/.git/worktrees/") else { return nil }
        return canonical(String(standardized[..<range.lowerBound]))
    }

    /// Chemin réel (`/var/…` → `/private/var/…`), comme git l'écrit.
    static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Worktrees secondaires d'un dépôt, avec leur état.
    public static func list(repository: String) async -> [Worktree] {
        let q = Shell.quote(repository)
        let result = await Shell.run("git -C \(q) worktree list --porcelain")
        guard result.status == 0 else { return [] }
        let entries = parsePorcelain(result.output)
        guard entries.count > 1 else { return [] }

        var bases: [String] = []
        for branch in baseBranches {
            for ref in ["refs/heads/\(branch)", "refs/remotes/origin/\(branch)"]
            where await Shell.run("git -C \(q) show-ref --verify --quiet \(ref)").status == 0 {
                bases.append(ref)
            }
        }

        var worktrees: [Worktree] = []
        for entry in entries.dropFirst() where !entry.bare && !entry.prunable {
            guard FileManager.default.fileExists(atPath: entry.path) else { continue }
            let status: Worktree.Status
            if entry.locked {
                status = .locked
            } else {
                let changes = await Shell.run("git -C \(Shell.quote(entry.path)) status --porcelain")
                let count = changes.output.split(separator: "\n").count
                if changes.status != 0 || count > 0 {
                    status = .dirty(max(count, 1))
                } else if let branch = entry.branch, baseBranches.contains(branch) {
                    status = .unmerged
                } else {
                    var mergedInto: String?
                    for base in bases where mergedInto == nil {
                        if await Shell.run(
                            "git -C \(q) merge-base --is-ancestor \(entry.head) \(base)").status == 0 {
                            mergedInto = base.replacingOccurrences(of: "refs/heads/", with: "")
                                .replacingOccurrences(of: "refs/remotes/", with: "")
                        }
                    }
                    status = mergedInto.map { .merged(into: $0) } ?? .unmerged
                }
            }
            worktrees.append(Worktree(
                path: entry.path, repository: entries[0].path, branch: entry.branch,
                head: entry.head, status: status, lastActivity: lastActivity(entry.path)))
        }
        return worktrees
    }

    /// Dernier changement : le dossier ou l'index git du worktree.
    static func lastActivity(_ path: String) -> Date {
        var candidates = [URL(fileURLWithPath: path)]
        let gitFile = URL(fileURLWithPath: path).appendingPathComponent(".git")
        if let text = try? String(contentsOf: gitFile, encoding: .utf8),
           let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir: ") }) {
            let gitdir = URL(fileURLWithPath: String(line.dropFirst("gitdir: ".count)), relativeTo:
                                URL(fileURLWithPath: path, isDirectory: true))
            candidates += [gitdir.appendingPathComponent("index"), gitdir.appendingPathComponent("HEAD")]
        }
        return candidates.compactMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }.max() ?? .distantPast
    }

    /// Retire le worktree avec git (sans `--force` : git refuse s'il reste des
    /// changements), puis supprime la branche si elle est fusionnée (`-d`, qui
    /// refuse elle aussi une branche non fusionnée).
    public static func remove(_ worktree: Worktree, deleteMergedBranch: Bool,
                              home: String = PathGuard.home, log: LogHandler) async throws {
        guard isRemovable(worktree.path, repository: worktree.repository, home: home) else {
            throw ExecutorError.unsafePath(worktree.path)
        }
        let repository = Shell.quote(worktree.repository)
        let command = "git -C \(repository) worktree remove \(Shell.quote(worktree.path))"
        await log("$ \(command)")
        let result = await Shell.run(command)
        guard result.status == 0 else {
            throw ExecutorError.commandFailed(command, result.status, result.output)
        }
        if deleteMergedBranch, worktree.isMerged, let branch = worktree.branch,
           !baseBranches.contains(branch) {
            let delete = "git -C \(repository) branch -d \(Shell.quote(branch))"
            await log("$ \(delete)")
            let deleted = await Shell.run(delete)
            if deleted.status != 0 {
                await log(String(localized: "Branche \(branch) gardée : \(deleted.output.trimmingCharacters(in: .whitespacesAndNewlines))"))
            }
        }
    }

    /// Revérifie avant suppression : dans le home, différent du dépôt
    /// principal, et toujours rattaché à ce dépôt.
    public static func isRemovable(_ path: String, repository: String, home: String = PathGuard.home) -> Bool {
        let standardized = canonical(URL(fileURLWithPath: path).standardizedFileURL.path)
        let main = canonical(URL(fileURLWithPath: repository).standardizedFileURL.path)
        let home = canonical(home)
        guard standardized.hasPrefix(home + "/"), standardized != main,
              !standardized.hasPrefix(home + "/Library/") else { return false }
        return mainRepository(gitFile: URL(fileURLWithPath: standardized).appendingPathComponent(".git")) == main
    }
}
