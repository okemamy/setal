import Foundation
import SetalCore

struct WorktreeRow: Identifiable {
    let worktree: Worktree
    var size: Int64?
    var selected: Bool
    var state: RowState = .measuring

    var id: String { worktree.id }
}

struct RepositoryGroup: Identifiable {
    let path: String
    let rows: [WorktreeRow]

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var total: Int64 { rows.compactMap(\.size).reduce(0, +) }
}

@MainActor
final class WorktreesModel: ObservableObject {
    enum Phase { case idle, scanning, measuring, cleaning }

    @Published var rows: [WorktreeRow] = []
    @Published var phase: Phase = .idle
    @Published var hasScanned = false
    @Published var deleteMergedBranches: Bool {
        didSet { UserDefaults.standard.set(deleteMergedBranches, forKey: "worktreesDeleteBranches") }
    }

    /// Dossier de code, partagé avec l'onglet Projets.
    var root: () -> String = { ProjectScanner.suggestedRoot() }
    var onLog: ((String) -> Void)?
    var onCleaned: ((Int64) -> Void)?

    init() {
        deleteMergedBranches = UserDefaults.standard.object(forKey: "worktreesDeleteBranches") as? Bool ?? true
    }

    var isBusy: Bool { phase != .idle }

    var groups: [RepositoryGroup] {
        Dictionary(grouping: rows, by: \.worktree.repository)
            .map { RepositoryGroup(path: $0.key, rows: $0.value.sorted { ($0.size ?? 0) > ($1.size ?? 0) }) }
            .sorted { $0.total > $1.total }
    }

    var selectedRows: [WorktreeRow] { rows.filter { $0.selected && $0.worktree.isRemovable } }
    var selectedTotal: Int64 { selectedRows.compactMap(\.size).reduce(0, +) }
    var grandTotal: Int64 { rows.compactMap(\.size).reduce(0, +) }

    func selectFinished() {
        for index in rows.indices where rows[index].state == .ready {
            rows[index].selected = rows[index].worktree.isFinished()
        }
    }

    func selectAll(_ value: Bool) {
        for index in rows.indices where rows[index].state == .ready {
            rows[index].selected = value && rows[index].worktree.isRemovable
        }
    }

    func setSelected(_ id: String, _ value: Bool) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].selected = value && rows[index].worktree.isRemovable
    }

    func scan() async {
        guard !isBusy else { return }
        phase = .scanning
        let root = self.root()
        let repositories = await Task.detached(priority: .userInitiated) {
            Worktrees.repositories(under: root)
        }.value
        var found: [Worktree] = []
        await withTaskGroup(of: [Worktree].self) { group in
            for repository in repositories {
                group.addTask { await Worktrees.list(repository: repository) }
            }
            for await worktrees in group { found += worktrees }
        }
        rows = found.map { WorktreeRow(worktree: $0, selected: false) }
        hasScanned = true
        phase = .measuring

        await withTaskGroup(of: (String, Int64).self) { group in
            var pending = found.makeIterator()
            for _ in 0..<4 {
                guard let next = pending.next() else { break }
                group.addTask { (next.path, await Executor.diskUsage([next.path])) }
            }
            for await (path, size) in group {
                if let index = rows.firstIndex(where: { $0.id == path }) {
                    rows[index].size = size
                    rows[index].state = .ready
                }
                if let next = pending.next() {
                    group.addTask { (next.path, await Executor.diskUsage([next.path])) }
                }
            }
        }
        selectFinished()
        phase = .idle
    }

    func clean() async {
        guard !isBusy else { return }
        let targets = selectedRows
        guard !targets.isEmpty else { return }
        phase = .cleaning
        let startFree = DiskSpace.free()
        let deleteBranches = deleteMergedBranches
        onLog?(String(localized: "Retrait de \(targets.count) worktree(s)"))

        for target in targets {
            guard let index = rows.firstIndex(where: { $0.id == target.id }) else { continue }
            rows[index].state = .cleaning
            do {
                try await Worktrees.remove(target.worktree, deleteMergedBranch: deleteBranches) { [weak self] line in
                    await self?.onLog?("   " + line)
                }
                rows[index].state = .done(freed: target.size ?? 0)
                rows[index].selected = false
            } catch {
                rows[index].state = .failed(error.localizedDescription)
                onLog?("   ✗ \(error.localizedDescription)")
            }
        }

        let freed = max(0, DiskSpace.free() - startFree)
        onLog?(String(localized: "Terminé — libre : \(Format.bytes(DiskSpace.free())) (+\(Format.bytes(freed)))"))
        onCleaned?(freed)
        phase = .idle
    }
}
