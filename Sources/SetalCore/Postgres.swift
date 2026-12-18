import Foundation

/// Bases PostgreSQL créées par les suites de tests : `app_test`, `app_test-3`
/// (tests parallèles), `app_test_lot1812` (une base par worktree)…
///
/// Elles se recréent au prochain lancement des tests, mais s'accumulent :
/// chaque worktree et chaque processus de test parallèle laisse la sienne.
public enum PostgresTestDatabases {
    /// `psql` du PATH, sans `.psqlrc`, sur la base d'administration `postgres`.
    static let psql = "psql -X -q -A -t -d postgres"

    public struct Database: Equatable, Sendable {
        public let name: String
        public let size: Int64
        public let inUse: Bool
    }

    /// Le nom contient le mot `test` isolé par `_` ou `-` : `wassaapp_test`,
    /// `backend_pro_test_adresse_3`, `api-test-2`. Jamais `contest`, `testimonials`
    /// ni une base de développement ou de production.
    public static func isTestDatabase(_ name: String) -> Bool {
        let lowered = name.lowercased()
        if ["postgres", "template0", "template1"].contains(lowered) { return false }
        let words = lowered.split(whereSeparator: { $0 == "_" || $0 == "-" })
        if words.contains("development") || words.contains("production") { return false }
        return words.contains("test")
    }

    /// Lignes `nom|taille|connexions` de `query`.
    public static func parse(_ output: String) -> [Database] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, let size = Int64(parts[1]), let connections = Int(parts[2]),
                  isTestDatabase(parts[0]) else { return nil }
            return Database(name: parts[0], size: size, inUse: connections > 0)
        }
    }

    /// `pg_database_size` parcourt le dossier de chaque base : plus d'une minute
    /// pour un millier de bases. On ne la demande que pour mesurer.
    static func query(sizes: Bool) -> String {
        let size = sizes
            ? "CASE WHEN has_database_privilege(d.oid, 'CONNECT') THEN pg_database_size(d.oid) ELSE 0 END"
            : "0"
        return "SELECT d.datname, \(size), "
            + "(SELECT count(*) FROM pg_stat_activity a WHERE a.datname = d.datname) "
            + "FROM pg_database d WHERE NOT d.datistemplate"
    }

    static func list(sizes: Bool = false) async -> [Database]? {
        let result = await Shell.run("\(psql) -F '|' -c \(Shell.quote(query(sizes: sizes))) 2>/dev/null")
        return result.status == 0 ? parse(result.output) : nil
    }

    /// Serveur joignable et au moins une base de test.
    public static func isAvailable() async -> Bool {
        guard await Shell.run("command -v psql >/dev/null").status == 0 else { return false }
        return !(await list() ?? []).isEmpty
    }

    /// Taille cumulée des bases de test que le nettoyage supprimerait.
    public static func reclaimable() async -> Int64? {
        guard let databases = await list(sizes: true) else { return nil }
        return databases.filter { !$0.inUse }.map(\.size).reduce(0, +)
    }

    public static func quoteIdentifier(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// Instructions `DROP DATABASE` pour les bases inutilisées. Les bases
    /// ouvertes (serveur Rails, console, tests en cours) sont laissées.
    public static func dropScript(for databases: [Database]) -> String {
        databases.filter { !$0.inUse && isTestDatabase($0.name) }
            .map { "DROP DATABASE IF EXISTS \(quoteIdentifier($0.name));" }
            .joined(separator: "\n")
    }

    static func drop(log: LogHandler) async throws {
        guard let databases = await list() else {
            throw ExecutorError.commandFailed("psql", 1, String(localized: "Serveur PostgreSQL injoignable."))
        }
        let busy = databases.filter(\.inUse)
        let script = dropScript(for: databases)
        guard !script.isEmpty else {
            await log(String(localized: "Aucune base de test à supprimer."))
            return
        }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("setal-drop-\(UUID().uuidString).sql")
        try script.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }

        // Une instruction par base : une base devenue occupée entre-temps
        // échoue seule, les autres continuent.
        let result = await Shell.run("\(psql) -v ON_ERROR_STOP=0 -f \(Shell.quote(file.path)) 2>&1")
        let failures = result.output.split(whereSeparator: \.isNewline).filter { $0.contains("ERROR") }
        let dropped = databases.count - busy.count - failures.count
        await log(String(localized: "\(dropped) base(s) de test supprimée(s)"))
        if !busy.isEmpty {
            await log(String(localized: "Laissées car ouvertes : \(busy.map(\.name).joined(separator: ", "))"))
        }
        for failure in failures.prefix(5) { await log(String(failure)) }
    }
}
