import Foundation
import SetalCore

struct ProcessRow: Identifiable {
    let process: DevProcess
    var selected: Bool
    var state: RowState = .ready

    var id: Int32 { process.id }
}

@MainActor
final class MemoryModel: ObservableObject {
    enum Phase { case idle, scanning, stopping }

    /// Un serveur de langage ou un démon de build ouvert depuis plus longtemps
    /// est présélectionné.
    static let staleAfter: TimeInterval = 86_400

    @Published var status = MemoryStatus.current()
    @Published var rows: [ProcessRow] = []
    @Published var heavyApps: [HeavyApp] = []
    @Published var phase: Phase = .idle
    @Published var hasScanned = false

    var onLog: ((String) -> Void)?

    var isBusy: Bool { phase != .idle }
    var selectedRows: [ProcessRow] { rows.filter { $0.selected && $0.state == .ready } }
    var selectedTotal: Int64 { selectedRows.map(\.process.footprint).reduce(0, +) }

    static func isStale(_ process: DevProcess) -> Bool {
        (process.kind == .languageServer || process.kind == .buildDaemon) && process.uptime >= staleAfter
    }

    func refreshStatus() {
        status = MemoryStatus.current()
    }

    func scan() async {
        guard !isBusy else { return }
        phase = .scanning
        refreshStatus()
        let snapshot = await DevProcesses.snapshot()
        rows = snapshot.processes.map { ProcessRow(process: $0, selected: Self.isStale($0)) }
        heavyApps = snapshot.heavyApps
        hasScanned = true
        phase = .idle
    }

    func selectStale() {
        for index in rows.indices where rows[index].state == .ready {
            rows[index].selected = Self.isStale(rows[index].process)
        }
    }

    func selectAll(_ value: Bool) {
        for index in rows.indices where rows[index].state == .ready { rows[index].selected = value }
    }

    func setSelected(_ id: Int32, _ value: Bool) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].selected = value
    }

    func stop() async {
        guard !isBusy else { return }
        let targets = selectedRows
        guard !targets.isEmpty else { return }
        phase = .stopping
        onLog?(String(localized: "Arrêt de \(targets.count) processus"))

        for target in targets {
            guard let index = rows.firstIndex(where: { $0.id == target.id }) else { continue }
            rows[index].state = .cleaning
            do {
                try await DevProcesses.stop(target.process) { [weak self] line in
                    await self?.onLog?("   " + line)
                }
                rows[index].state = .done(freed: target.process.footprint)
                rows[index].selected = false
            } catch {
                rows[index].state = .failed(error.localizedDescription)
                onLog?("   ✗ \(error.localizedDescription)")
            }
        }

        // Laisser le temps aux processus de se terminer avant de relire la mémoire.
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        refreshStatus()
        phase = .idle
    }
}
