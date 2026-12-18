import Darwin
import Foundation

/// État de la mémoire vive, comme le montre le Moniteur d'activité.
public struct MemoryStatus: Sendable {
    public enum Pressure: Int, Sendable {
        case normal = 1, warning = 2, critical = 4
    }

    public let physical: Int64
    /// Mémoire des apps + mémoire câblée + mémoire compressée.
    public let used: Int64
    public let swapUsed: Int64
    public let swapTotal: Int64
    public let pressure: Pressure

    public static func current() -> MemoryStatus {
        MemoryStatus(physical: Int64(ProcessInfo.processInfo.physicalMemory), used: usedMemory(),
                     swapUsed: swap().used, swapTotal: swap().total, pressure: pressure())
    }

    static func usedMemory() -> Int64 {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pages = Int64(stats.internal_page_count) - Int64(stats.purgeable_count)
            + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        return max(0, pages) * Int64(vm_kernel_page_size)
    }

    static func swap() -> (used: Int64, total: Int64) {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return (0, 0) }
        return (Int64(usage.xsu_used), Int64(usage.xsu_total))
    }

    static func pressure() -> Pressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return Pressure(rawValue: Int(level)) ?? .normal
    }
}

/// Un processus de développement qui tourne peut-être pour rien : serveur de
/// langage ouvert depuis des jours, démon Gradle, serveur Rails oublié,
/// machine virtuelle Docker…
public struct DevProcess: Identifiable, Hashable, Sendable {
    public enum Kind: Int, CaseIterable, Sendable {
        case languageServer, buildDaemon, devServer, database, virtualMachine, emulator
    }

    public enum Stop: Hashable, Sendable {
        /// SIGTERM : le processus se termine proprement.
        case terminate
        /// `brew services stop <formule>` : sinon launchd le relance.
        case brewService(String)
        /// Quitter une app par son identifiant (Docker Desktop).
        case quitApp(String)
        /// Commande d'arrêt de l'outil (`orb stop`, `colima stop`).
        case command(String)
    }

    public let pid: Int32
    public let name: String
    public let command: String
    public let kind: Kind
    public let stop: Stop
    /// Mémoire du processus et de ses enfants, swap et compression compris.
    public let footprint: Int64
    public let uptime: TimeInterval

    public var id: Int32 { pid }

    /// Commande à taper dans un terminal pour l'arrêter (édition Mac App Store,
    /// où Setal ne peut pas le faire elle-même).
    public var stopCommand: String {
        switch stop {
        case .terminate: "kill \(pid)"
        case .brewService(let formula): "brew services stop \(formula)"
        case .quitApp(let bundleID): "osascript -e 'tell application id \"\(bundleID)\" to quit'"
        case .command(let command): command
        }
    }
}

/// Une app gourmande, pour information : Setal ne la quitte pas.
public struct HeavyApp: Identifiable, Hashable, Sendable {
    public let name: String
    public let processes: Int
    public let footprint: Int64
    public var id: String { name }
}

public enum DevProcesses {
    struct PSLine: Equatable {
        let pid: Int32
        let ppid: Int32
        let uptime: TimeInterval
        let command: String
    }

    /// `ps -axww -o pid=,ppid=,etime=,command=`.
    static func parsePS(_ output: String) -> [PSLine] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard fields.count == 4, let pid = Int32(fields[0]), let ppid = Int32(fields[1]),
                  let uptime = parseElapsed(String(fields[2])) else { return nil }
            return PSLine(pid: pid, ppid: ppid, uptime: uptime, command: String(fields[3]))
        }
    }

    /// `[[jj-]hh:]mm:ss` → secondes.
    static func parseElapsed(_ text: String) -> TimeInterval? {
        var days = 0.0
        var rest = Substring(text)
        if let dash = rest.firstIndex(of: "-") {
            guard let value = Double(rest[..<dash]) else { return nil }
            days = value
            rest = rest[rest.index(after: dash)...]
        }
        let parts = rest.split(separator: ":").map { Double($0) }
        guard (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let values = parts.compactMap { $0 }
        let seconds = values.reduce(0) { $0 * 60 + $1 }
        return days * 86_400 + seconds
    }

    struct Match {
        let name: String
        let kind: DevProcess.Kind
        let stop: DevProcess.Stop
    }

    /// Reconnaît un processus de développement à sa ligne de commande.
    /// `dockerDesktop` : Docker Desktop tourne (la machine virtuelle est la sienne).
    static func classify(_ command: String, dockerDesktop: Bool = false) -> Match? {
        let lower = command.lowercased()
        let executable = lower.split(separator: " ").first.map { ($0 as NSString).lastPathComponent } ?? ""
        func has(_ text: String) -> Bool { lower.contains(text) }

        // Démons de build d'abord : l'extension Java de VS Code lance
        // Gradle avec son propre Java.
        if has("org.gradle.launcher.daemon") || has("gradledaemon") {
            return Match(name: "Gradle daemon", kind: .buildDaemon, stop: .terminate)
        }
        if has("kotlincompiledaemon") || has("kotlin-daemon") {
            return Match(name: "Kotlin daemon", kind: .buildDaemon, stop: .terminate)
        }
        if has("flutter_tools.snapshot") && has("daemon") {
            return Match(name: "Flutter daemon", kind: .buildDaemon, stop: .terminate)
        }

        // Serveurs de langage des éditeurs.
        let languageServers: [(String, String)] = [
            ("ruby-lsp", "Ruby LSP"), ("solargraph", "Solargraph"), ("sourcekit-lsp", "SourceKit-LSP"),
            ("kotlin-language-server", "Kotlin LSP"), ("kotlin-lsp", "Kotlin LSP"),
            ("tsserver", "TypeScript"), ("gopls", "gopls"), ("rust-analyzer", "rust-analyzer"),
            ("pyright", "Pyright"), ("intelephense", "Intelephense"), ("elixir-ls", "ElixirLS"),
            ("tailwindcss-language-server", "Tailwind CSS LSP"), ("vscode-eslint", "ESLint"),
        ]
        if let (_, name) = languageServers.first(where: { has($0.0) }) {
            return Match(name: name, kind: .languageServer, stop: .terminate)
        }
        if executable == "java", has("jdt.ls") || has("redhat.java") || has("jdtls") {
            return Match(name: "Java LSP", kind: .languageServer, stop: .terminate)
        }
        if executable == "dart", has("language-server") || has("analysis_server") {
            return Match(name: "Dart analysis server", kind: .languageServer, stop: .terminate)
        }

        // Serveurs de développement.
        let devServers: [(String, String)] = [
            ("puma", "Puma"), ("rails server", "Rails"), ("bin/rails s", "Rails"),
            ("foreman start", "Foreman (bin/dev)"), ("overmind", "Overmind (bin/dev)"),
            ("sidekiq", "Sidekiq"), ("solid_queue", "Solid Queue"), ("bin/jobs", "Solid Queue"),
            ("next dev", "Next.js"), ("next-server", "Next.js"), ("node_modules/.bin/vite", "Vite"),
            ("webpack serve", "webpack"), ("webpack-dev-server", "webpack"),
            ("nodemon", "nodemon"), ("nest start", "NestJS"), ("react-native start", "Metro"),
        ]
        if let (_, name) = devServers.first(where: { has($0.0) }) {
            return Match(name: name, kind: .devServer, stop: .terminate)
        }
        if (has("tailwindcss") || has("esbuild")) && has("--watch") {
            return Match(name: has("tailwindcss") ? "Tailwind (watch)" : "esbuild (watch)",
                         kind: .devServer, stop: .terminate)
        }

        // Bases de données : seulement le processus principal, arrêté par
        // Homebrew quand il le gère.
        let databases: [(String, String)] = [
            ("postgres", "PostgreSQL"), ("redis-server", "Redis"), ("mysqld", "MySQL"),
            ("mongod", "MongoDB"), ("memcached", "Memcached"),
        ]
        if let (_, name) = databases.first(where: { executable == $0.0 }) {
            if name == "PostgreSQL", !(has(" -d ") || has(" -D ")) { return nil }
            guard let formula = brewFormula(command) else { return nil }
            return Match(name: name, kind: .database, stop: .brewService(formula))
        }

        // Machines virtuelles et émulateurs.
        if has("com.apple.virtualization.virtualmachine") && dockerDesktop {
            return Match(name: "Docker Desktop", kind: .virtualMachine, stop: .quitApp("com.docker.docker"))
        }
        if executable == "orbstack" || has("orbstack helper") {
            return Match(name: "OrbStack", kind: .virtualMachine, stop: .command("orb stop"))
        }
        if executable == "limactl" && has("colima") {
            return Match(name: "Colima", kind: .virtualMachine, stop: .command("colima stop"))
        }
        if executable.hasPrefix("qemu-system") && has("-avd") {
            return Match(name: "Android Emulator", kind: .emulator, stop: .terminate)
        }
        return nil
    }

    /// `/opt/homebrew/opt/postgresql@17/bin/postgres` → `postgresql@17`.
    static func brewFormula(_ command: String) -> String? {
        for prefix in ["/opt/homebrew/opt/", "/usr/local/opt/", "/opt/homebrew/Cellar/", "/usr/local/Cellar/"] {
            guard let range = command.range(of: prefix) else { continue }
            let formula = command[range.upperBound...].prefix { $0 != "/" }
            return formula.isEmpty ? nil : String(formula)
        }
        return nil
    }

    /// Empreinte mémoire (`phys_footprint`, celle du Moniteur d'activité).
    static func footprint(_ pid: Int32) -> Int64 {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        if result == 0 { return Int64(info.ri_phys_footprint) }
        // Bac à sable : proc_pid_rusage est refusé, la mémoire résidente reste lisible.
        var task = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, size) == size ? Int64(task.pti_resident_size) : 0
    }

    /// Table des processus lue avec sysctl, au même format que `ps`.
    static func kernelProcessTable(now: Date = Date()) -> [PSLine] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
        let capacity = size / MemoryLayout<kinfo_proc>.stride + 16
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: capacity)
        size = capacity * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &procs, &size, nil, 0) == 0 else { return [] }
        let count = size / MemoryLayout<kinfo_proc>.stride
        return procs.prefix(count).compactMap { proc in
            let pid = proc.kp_proc.p_pid
            guard pid > 0, let command = arguments(of: pid) else { return nil }
            let start = proc.kp_proc.p_un.__p_starttime
            let started = Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
            return PSLine(pid: pid, ppid: proc.kp_eproc.e_ppid,
                          uptime: max(0, now.timeIntervalSince(started)), command: command)
        }
    }

    /// Ligne de commande complète (KERN_PROCARGS2), arguments séparés par des espaces.
    static func arguments(of pid: Int32) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return parseProcArgs(Array(buffer.prefix(size)))
    }

    /// Format KERN_PROCARGS2 : argc (Int32), chemin de l'exécutable, zéros de
    /// remplissage, puis argc chaînes terminées par zéro.
    static func parseProcArgs(_ bytes: [UInt8]) -> String? {
        guard bytes.count > 4 else { return nil }
        let argc = Int(bytes.withUnsafeBytes { $0.load(as: Int32.self) })
        var index = 4
        while index < bytes.count, bytes[index] != 0 { index += 1 }   // chemin de l'exécutable
        while index < bytes.count, bytes[index] == 0 { index += 1 }   // remplissage
        var arguments: [String] = []
        while arguments.count < argc, index < bytes.count {
            let start = index
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            arguments.append(String(decoding: bytes[start..<index], as: UTF8.self))
            index += 1
        }
        return arguments.isEmpty ? nil : arguments.joined(separator: " ")
    }

    public struct Snapshot: Sendable {
        public let processes: [DevProcess]
        public let heavyApps: [HeavyApp]
    }

    /// Setal peut-elle arrêter des processus ? Pas dans le bac à sable.
    public static var canStop: Bool { !Sandbox.isActive }

    /// La mémoire réelle (swap et compression compris) est-elle lisible ?
    /// Pas dans le bac à sable : `proc_pid_rusage` y est refusé.
    public static var measuresFootprint: Bool { !Sandbox.isActive }

    public static func snapshot() async -> Snapshot {
        let lines: [PSLine]
        if Sandbox.isActive {
            // `ps` est interdit dans le bac à sable ; sysctl reste permis.
            lines = kernelProcessTable()
        } else {
            lines = parsePS(await Shell.run("ps -axww -o pid=,ppid=,etime=,command=").output)
        }
        let own = ownLineage(lines)
        var children: [Int32: [Int32]] = [:]
        for line in lines { children[line.ppid, default: []].append(line.pid) }
        var footprints: [Int32: Int64] = [:]
        for line in lines { footprints[line.pid] = footprint(line.pid) }

        func tree(_ pid: Int32) -> (footprint: Int64, count: Int) {
            var total = footprints[pid] ?? 0
            var count = 1
            var stack = children[pid] ?? []
            var seen: Set<Int32> = [pid]
            while let next = stack.popLast() {
                guard seen.insert(next).inserted else { continue }
                total += footprints[next] ?? 0
                count += 1
                stack += children[next] ?? []
            }
            return (total, count)
        }

        let dockerDesktop = lines.contains { $0.command.contains("com.docker.backend") }
        let parents = Dictionary(lines.map { ($0.pid, $0.ppid) }, uniquingKeysWith: { first, _ in first })
        let matches = lines.filter { !own.contains($0.pid) }.compactMap { line in
            classify(line.command, dockerDesktop: dockerDesktop).map { (line, $0) }
        }
        let listed = Set(matches.map(\.0.pid))
        // Un processus dont un ancêtre est déjà listé (le serveur Puma lancé
        // par `bin/dev`, ses workers) est compté dans cet ancêtre.
        func hasListedAncestor(_ pid: Int32) -> Bool {
            var current = parents[pid]
            var steps = 0
            while let ancestor = current, ancestor > 1, steps < 64 {
                if listed.contains(ancestor) { return true }
                current = parents[ancestor]
                steps += 1
            }
            return false
        }
        let processes = matches.filter { !hasListedAncestor($0.0.pid) }.map { line, match in
            DevProcess(pid: line.pid, name: match.name, command: line.command, kind: match.kind,
                       stop: match.stop, footprint: tree(line.pid).footprint, uptime: line.uptime)
        }

        // Apps : processus principaux d'un `.app` lancés par launchd.
        var apps: [String: (count: Int, footprint: Int64)] = [:]
        for line in lines where line.ppid == 1 && !own.contains(line.pid) {
            guard let name = appName(line.command) else { continue }
            let (footprint, count) = tree(line.pid)
            apps[name, default: (0, 0)].count += count
            apps[name, default: (0, 0)].footprint += footprint
        }
        let heavyApps = apps.map { HeavyApp(name: $0.key, processes: $0.value.count, footprint: $0.value.footprint) }
            .filter { $0.footprint >= 300_000_000 }
            .sorted { $0.footprint > $1.footprint }
            .prefix(6)
        // Sans la mémoire réelle (bac à sable), les plus anciens d'abord.
        let sorted = measuresFootprint ? processes.sorted { $0.footprint > $1.footprint }
                                       : processes.sorted { $0.uptime > $1.uptime }
        return Snapshot(processes: sorted, heavyApps: Array(heavyApps))
    }

    /// Setal et ses parents : jamais proposés à l'arrêt.
    static func ownLineage(_ lines: [PSLine]) -> Set<Int32> {
        var result: Set<Int32> = []
        var pid = getpid()
        while pid > 1, result.insert(pid).inserted {
            guard let parent = lines.first(where: { $0.pid == pid })?.ppid else { break }
            pid = parent
        }
        return result
    }

    /// `/Applications/Brave Browser.app/Contents/MacOS/Brave Browser --flag` → `Brave Browser`.
    static func appName(_ command: String) -> String? {
        guard let range = command.range(of: ".app/Contents/MacOS/") else { return nil }
        let bundle = command[..<range.lowerBound]
        guard let slash = bundle.lastIndex(of: "/") else { return nil }
        let name = String(bundle[bundle.index(after: slash)...])
        return name == "Setal" ? nil : name
    }

    /// Arrête un processus, après avoir vérifié que le PID désigne toujours la
    /// même commande (un PID peut être réutilisé).
    public static func stop(_ process: DevProcess, log: LogHandler) async throws {
        switch process.stop {
        case .terminate:
            let current = await Shell.run("ps -ww -o command= -p \(process.pid)").output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard current == process.command else {
                await log(String(localized: "\(process.name) s'est déjà arrêté."))
                return
            }
            guard kill(process.pid, SIGTERM) == 0 else {
                throw ExecutorError.commandFailed("kill \(process.pid)", errno, String(cString: strerror(errno)))
            }
            await log(String(localized: "Arrêté : \(process.name) (PID \(process.pid))"))
        case .brewService(let formula):
            try await Executor.perform(.shell("brew services stop \(Shell.quote(formula))"), log: log)
        case .quitApp(let bundleID):
            try await Executor.perform(.shell("osascript -e 'tell application id \"\(bundleID)\" to quit'"), log: log)
        case .command(let command):
            try await Executor.perform(.shell(command), log: log)
        }
    }
}
