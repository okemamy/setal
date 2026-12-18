import SetalCore
import SwiftUI

struct WorktreesView: View {
    @ObservedObject var worktrees: WorktreesModel
    @ObservedObject var projects: ProjectsModel
    @Binding var showLog: Bool
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            content
            Divider()
            footer
        }
        .confirmationDialog(
            "Retirer les worktrees sélectionnés ?",
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("Retirer", role: .destructive) { Task { await worktrees.clean() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(.secondary)
            Text(verbatim: abbreviate(projects.root))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(projects.root)
            Text("dossier de l'onglet Projets").font(.caption).foregroundStyle(.tertiary)
            Spacer()
            Toggle("Supprimer aussi les branches fusionnées", isOn: $worktrees.deleteMergedBranches)
                .toggleStyle(.checkbox)
                .disabled(worktrees.isBusy)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        if worktrees.phase == .scanning {
            placeholder {
                ProgressView()
                Text("Recherche des worktrees git…").foregroundStyle(.secondary)
            }
        } else if !worktrees.hasScanned {
            placeholder {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 40)).foregroundStyle(.secondary)
                Text("Worktrees git terminés").font(.headline)
                Text("Un worktree par lot, c'est pratique, mais chacun garde une copie du projet avec ses node_modules, build et Pods. Setal repère ceux dont la branche est fusionnée et sans modification, et les retire avec git.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 480)
                Button("Chercher les worktrees") { Task { await worktrees.scan() } }
                    .buttonStyle(.borderedProminent)
                    .tint(.setalGreen)
            }
        } else if worktrees.rows.isEmpty {
            placeholder {
                Image(systemName: "checkmark.seal").font(.system(size: 40)).foregroundStyle(Color.setalGreen)
                Text("Aucun worktree secondaire trouvé.").foregroundStyle(.secondary)
            }
        } else {
            List {
                ForEach(worktrees.groups) { group in
                    Section {
                        ForEach(group.rows) { row in WorktreeRowView(worktrees: worktrees, row: row) }
                    } header: {
                        HStack {
                            Text(verbatim: group.name).font(.headline)
                            Text(verbatim: abbreviate((group.path as NSString).deletingLastPathComponent))
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(Format.bytes(group.total))
                                .font(.callout.weight(.semibold).monospacedDigit())
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
        }
    }

    private func placeholder<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 12, content: content)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Menu("Sélection") {
                Button("Terminés (fusionnés, inactifs depuis 24 h)") { worktrees.selectFinished() }
                Button("Tous ceux qui peuvent être retirés") { worktrees.selectAll(true) }
                Divider()
                Button("Aucun") { worktrees.selectAll(false) }
            }
            .fixedSize()
            .disabled(worktrees.isBusy || worktrees.rows.isEmpty)

            Button {
                Task { await worktrees.scan() }
            } label: {
                Label("Analyser", systemImage: "arrow.clockwise")
            }
            .disabled(worktrees.isBusy)

            Button {
                showLog = true
            } label: {
                Label("Journal", systemImage: "text.alignleft")
            }

            Spacer()

            if worktrees.isBusy {
                ProgressView().controlSize(.small)
            }
            Text(summary).foregroundStyle(.secondary)

            Button {
                confirm = true
            } label: {
                Label("Retirer", systemImage: "trash")
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.setalGreen)
            .controlSize(.large)
            .disabled(worktrees.isBusy || worktrees.selectedRows.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var summary: String {
        guard worktrees.hasScanned, !worktrees.rows.isEmpty else { return "" }
        let count = worktrees.selectedRows.count
        if count == 0 {
            return String(localized: "\(worktrees.rows.count) worktree(s) · \(Format.bytes(worktrees.grandTotal)) au total")
        }
        return String(localized: "\(count) élément(s) · environ \(Format.bytes(worktrees.selectedTotal))")
    }

    private var confirmMessage: String {
        var lines = [String(localized: "git worktree remove retire chaque dossier. Les commits restent dans leur branche ; les fichiers ignorés par git (.env, node_modules, build…) sont supprimés.")]
        if worktrees.deleteMergedBranches {
            lines.append(String(localized: "Les branches fusionnées sont supprimées avec git branch -d, qui refuse toute branche non fusionnée."))
        }
        return lines.joined(separator: "\n\n")
    }
}

struct WorktreeRowView: View {
    @ObservedObject var worktrees: WorktreesModel
    let row: WorktreeRow

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { row.selected },
                set: { worktrees.setSelected(row.id, $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(worktrees.isBusy || row.state != .ready || !row.worktree.isRemovable)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(verbatim: row.worktree.name)
                        .font(.system(.body, design: .monospaced))
                    StatusBadge(status: row.worktree.status)
                }
                HStack(spacing: 8) {
                    if let branch = row.worktree.branch {
                        Label(branch, systemImage: "arrow.triangle.branch")
                    } else {
                        Label("HEAD détachée", systemImage: "arrow.triangle.branch")
                    }
                    Text(activity)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if case .failed(let message) = row.state {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            }

            Spacer()

            status.frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.leading, 8)
        .opacity(row.worktree.isRemovable ? 1 : 0.55)
    }

    private var activity: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let relative = formatter.localizedString(for: row.worktree.lastActivity, relativeTo: Date())
        return String(localized: "modifié \(relative)")
    }

    @ViewBuilder
    private var status: some View {
        switch row.state {
        case .measuring, .pending, .cleaning:
            ProgressView().controlSize(.small)
        case .done(let freed):
            Label("+\(Format.bytes(freed))", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.setalGreen)
                .font(.callout.weight(.semibold).monospacedDigit())
        case .failed(let message):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help(message)
        case .ready:
            Text(Format.bytes(row.size ?? 0))
                .font(.callout.monospacedDigit())
                .foregroundStyle((row.size ?? 0) >= 1_000_000_000 ? .primary : .secondary)
        }
    }
}

struct StatusBadge: View {
    let status: Worktree.Status

    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
            .help(help)
    }

    private var label: String {
        switch status {
        case .merged(let base): String(localized: "Fusionnée dans \(base)")
        case .unmerged: String(localized: "Non fusionnée")
        case .dirty(let count): String(localized: "\(count) modification(s)")
        case .locked: String(localized: "Verrouillé")
        }
    }

    private var help: String {
        switch status {
        case .merged: String(localized: "Tout le travail est dans la branche principale.")
        case .unmerged: String(localized: "Retirer le dossier garde la branche et ses commits.")
        case .dirty: String(localized: "Changements non commités : commite-les ou jette-les avant de retirer ce worktree.")
        case .locked: String(localized: "Verrouillé avec git worktree lock.")
        }
    }

    private var color: Color {
        switch status {
        case .merged: .setalGreen
        case .unmerged: .orange
        case .dirty, .locked: .red
        }
    }
}
