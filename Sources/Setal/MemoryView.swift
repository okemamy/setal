import SetalCore
import SwiftUI

struct MemoryView: View {
    @ObservedObject var memory: MemoryModel
    @Binding var showLog: Bool
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            gauges
            Divider()
            content
            Divider()
            footer
        }
        .task {
            if !memory.hasScanned { await memory.scan() }
            // Jauges en direct tant que l'onglet est affiché.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                memory.refreshStatus()
            }
        }
        .confirmationDialog(
            "Arrêter les processus sélectionnés ?",
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("Arrêter", role: .destructive) { Task { await memory.stop() } }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(Set(memory.selectedRows.map(\.process.kind)).sorted { $0.rawValue < $1.rawValue }
                .map { "• \($0.title) : \($0.consequence)" }
                .joined(separator: "\n"))
        }
    }

    // MARK: Jauges

    private var gauges: some View {
        HStack(alignment: .top, spacing: 24) {
            MemoryGauge(
                title: String(localized: "Mémoire utilisée"),
                value: memory.status.used, total: memory.status.physical,
                warnAt: 0.85)
            MemoryGauge(
                title: String(localized: "Swap"),
                value: memory.status.swapUsed, total: memory.status.swapTotal,
                warnAt: 0.5)
            VStack(alignment: .leading, spacing: 6) {
                Text("Pression").font(.caption).foregroundStyle(.secondary)
                Text(pressureLabel)
                    .font(.headline)
                    .foregroundStyle(pressureColor)
                Text("Le swap se vide quand la mémoire se libère, ou au redémarrage.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 220, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var pressureLabel: String {
        switch memory.status.pressure {
        case .normal: String(localized: "Normale")
        case .warning: String(localized: "Élevée")
        case .critical: String(localized: "Critique")
        }
    }

    private var pressureColor: Color {
        switch memory.status.pressure {
        case .normal: .setalGreen
        case .warning: .orange
        case .critical: .red
        }
    }

    // MARK: Liste

    @ViewBuilder
    private var content: some View {
        if memory.phase == .scanning && !memory.hasScanned {
            VStack(spacing: 12) {
                ProgressView()
                Text("Recherche des processus de développement…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if memory.rows.isEmpty {
                    Label("Aucun processus de développement oublié.", systemImage: "checkmark.seal")
                        .foregroundStyle(.secondary)
                }
                ForEach(DevProcess.Kind.allCases, id: \.self) { kind in
                    let rows = memory.rows.filter { $0.process.kind == kind }
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows) { row in ProcessRowView(memory: memory, row: row) }
                        } header: {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(kind.title, systemImage: kind.symbol).font(.headline)
                                Text(kind.consequence).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !memory.heavyApps.isEmpty {
                    Section {
                        ForEach(memory.heavyApps) { app in
                            HStack {
                                Text(verbatim: app.name)
                                Text("\(app.processes) processus").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(Format.bytes(app.footprint))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(app.footprint >= 2_000_000_000 ? .primary : .secondary)
                            }
                            .padding(.leading, 8)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Apps les plus gourmandes", systemImage: "app.badge").font(.headline)
                            Text("Pour information : Setal ne les quitte pas. Fermer des onglets ou l'app libère cette mémoire.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
        }
    }

    // MARK: Pied

    private var footer: some View {
        HStack(spacing: 12) {
            if DevProcesses.canStop {
                Menu("Sélection") {
                Button("Ouverts depuis plus de 24 h") { memory.selectStale() }
                Button("Tout") { memory.selectAll(true) }
                Divider()
                Button("Aucun") { memory.selectAll(false) }
                }
                .fixedSize()
                .disabled(memory.isBusy || memory.rows.isEmpty)
            }

            Button {
                Task { await memory.scan() }
            } label: {
                Label("Actualiser", systemImage: "arrow.clockwise")
            }
            .disabled(memory.isBusy)

            Button {
                showLog = true
            } label: {
                Label("Journal", systemImage: "text.alignleft")
            }

            Spacer()

            if memory.isBusy {
                ProgressView().controlSize(.small)
            }
            if DevProcesses.canStop {
                Text(summary).foregroundStyle(.secondary)

                Button {
                    confirm = true
                } label: {
                    Label("Arrêter", systemImage: "stop.circle")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.setalGreen)
                .controlSize(.large)
                .disabled(memory.isBusy || memory.selectedRows.isEmpty)
            } else {
                Text("Édition App Store : copie la commande d'un processus pour l'arrêter dans le Terminal.")
                    .font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var summary: String {
        let count = memory.selectedRows.count
        guard count > 0 else { return "" }
        return String(localized: "\(count) processus · environ \(Format.bytes(memory.selectedTotal))")
    }
}

struct MemoryGauge: View {
    let title: String
    let value: Int64
    let total: Int64
    let warnAt: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text("\(Format.bytes(value)) sur \(Format.bytes(total))")
                .font(.headline.monospacedDigit())
            ProgressView(value: fraction)
                .tint(fraction >= 0.95 ? .red : fraction >= warnAt ? .orange : .setalGreen)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fraction: Double {
        total > 0 ? min(1, Double(value) / Double(total)) : 0
    }
}

struct ProcessRowView: View {
    @ObservedObject var memory: MemoryModel
    let row: ProcessRow

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if DevProcesses.canStop {
                Toggle("", isOn: Binding(
                    get: { row.selected },
                    set: { memory.setSelected(row.id, $0) }
                ))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(memory.isBusy || row.state != .ready)
                .padding(.top, 2)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(verbatim: row.process.name).font(.body.weight(.medium))
                    Text(uptime)
                        .font(.caption)
                        .foregroundStyle(MemoryModel.isStale(row.process) ? Color.orange : .secondary)
                }
                Text(verbatim: abbreviate(row.process.command))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.process.command)
                if case .failed(let message) = row.state {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            }

            Spacer()

            if !DevProcesses.canStop {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(row.process.stopCommand, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Copier la commande d'arrêt : \(row.process.stopCommand)"))
            }
            status.frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.leading, 8)
    }

    private var uptime: String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 1
        formatter.unitsStyle = .short
        let duration = formatter.string(from: max(60, row.process.uptime)) ?? ""
        return String(localized: "depuis \(duration)")
    }

    @ViewBuilder
    private var status: some View {
        switch row.state {
        case .pending, .measuring, .cleaning:
            ProgressView().controlSize(.small)
        case .done:
            Label("Arrêté", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.setalGreen)
                .font(.callout.weight(.semibold))
        case .failed(let message):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help(message)
        case .ready where !DevProcesses.measuresFootprint:
            // Bac à sable : seule la mémoire résidente est lisible, bien en
            // dessous de la réalité pour un processus passé en swap.
            EmptyView()
        case .ready:
            Text(Format.bytes(row.process.footprint))
                .font(.callout.weight(row.process.footprint >= 1_000_000_000 ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(row.process.footprint >= 500_000_000 ? .primary : .secondary)
        }
    }
}

extension DevProcess.Kind {
    var title: String {
        switch self {
        case .languageServer: String(localized: "Serveurs de langage")
        case .buildDaemon: String(localized: "Démons de build")
        case .devServer: String(localized: "Serveurs de développement")
        case .database: String(localized: "Bases de données")
        case .virtualMachine: String(localized: "Machines virtuelles")
        case .emulator: String(localized: "Émulateurs")
        }
    }

    var consequence: String {
        switch self {
        case .languageServer: String(localized: "L'éditeur le relance quand tu rouvres un fichier.")
        case .buildDaemon: String(localized: "Relancé automatiquement au prochain build.")
        case .devServer: String(localized: "Le serveur s'arrête : relance bin/dev ou npm run dev au besoin.")
        case .database: String(localized: "Arrêtée avec brew services stop : relance avec brew services start.")
        case .virtualMachine: String(localized: "Les conteneurs en cours s'arrêtent avec elle.")
        case .emulator: String(localized: "L'émulateur se ferme sans sauvegarder son état.")
        }
    }

    var symbol: String {
        switch self {
        case .languageServer: "text.cursor"
        case .buildDaemon: "gearshape.2"
        case .devServer: "server.rack"
        case .database: "cylinder.split.1x2"
        case .virtualMachine: "shippingbox"
        case .emulator: "iphone.gen1"
        }
    }
}
