import XCTest
@testable import SetalCore

final class PathGuardTests: XCTestCase {
    let home = "/Users/test"

    func testAllowsLibraryAndHiddenFolders() {
        XCTAssertTrue(PathGuard.isSafeToDelete("~/Library/Caches", home: home))
        XCTAssertTrue(PathGuard.isSafeToDelete("~/Library/Caches/com.example", home: home))
        XCTAssertTrue(PathGuard.isSafeToDelete("~/.gradle/caches", home: home))
    }

    func testRefusesTopLevelAndUserFolders() {
        XCTAssertFalse(PathGuard.isSafeToDelete("~", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("~/Library", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("~/.gradle", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("~/Documents/old", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("~/Codes/app/build", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("/Library/Caches", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("/Users/testother/Library/Caches", home: home))
    }

    func testRefusesTraversalAndPipBuildFolders() {
        XCTAssertFalse(PathGuard.isSafeToDelete("~/Library/../Documents/x", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete(
            "~/.venv/lib/python3.12/site-packages/pip/_internal/operations/build", home: home))
    }
}

final class DockerSizeTests: XCTestCase {
    func testParse() {
        XCTAssertEqual(DockerSize.parse("804.2MB (72%)"), 804_200_000)
        XCTAssertEqual(DockerSize.parse("21.58GB"), 21_580_000_000)
        XCTAssertEqual(DockerSize.parse("0B"), 0)
        XCTAssertEqual(DockerSize.parse("12kB"), 12_000)
        XCTAssertNil(DockerSize.parse("n/a"))
    }

    func testReclaimableFiltersTypes() {
        let output = """
        Images|804.2MB (72%)
        Containers|0B (0%)
        Local Volumes|614.3MB (7%)
        Build Cache|20.96GB
        """
        XCTAssertEqual(
            DockerSize.reclaimable(output, types: ["Images", "Containers", "Build Cache"]),
            804_200_000 + 20_960_000_000)
        XCTAssertEqual(DockerSize.reclaimable(output, types: ["Local Volumes"]), 614_300_000)
    }
}

final class CatalogTests: XCTestCase {
    func testIdsAreUnique() {
        let ids = Catalog.items.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    func testDataLossItemsAreNeverPreselected() {
        for item in Catalog.items where item.risk == .data {
            XCTAssertFalse(item.defaultSelected, item.id)
        }
    }

    func testEveryDeletablePathPassesTheGuard() {
        for item in Catalog.items {
            for path in item.deletablePaths {
                XCTAssertTrue(PathGuard.isSafeToDelete(path), "\(item.id): \(path)")
            }
            for path in item.containerPaths {
                XCTAssertTrue(PathGuard.isSafeContainer(path), "\(item.id): \(path)")
            }
        }
    }
}

final class PathGuardExceptionsTests: XCTestCase {
    let home = "/Users/test"

    func testTrashContentsCanBeEmptiedButNotOtherTopLevelFolders() {
        XCTAssertTrue(PathGuard.isSafeContainer("~/.Trash", home: home))
        XCTAssertTrue(PathGuard.isSafeToDelete("~/.Trash/old.zip", home: home))
        XCTAssertFalse(PathGuard.isSafeContainer("~/Library", home: home))
        XCTAssertFalse(PathGuard.isSafeContainer("~/Documents", home: home))
    }

    func testOnlyInstallersDirectlyInDownloadsMayBeTrashed() {
        XCTAssertTrue(PathGuard.isSafeToTrash("~/Downloads/Xcode_27.xip", home: home))
        XCTAssertTrue(PathGuard.isSafeToTrash("~/Downloads/Setup.DMG", home: home))
        XCTAssertFalse(PathGuard.isSafeToTrash("~/Downloads/thesis.pdf", home: home))
        XCTAssertFalse(PathGuard.isSafeToTrash("~/Downloads/sub/app.dmg", home: home))
        XCTAssertFalse(PathGuard.isSafeToTrash("~/Desktop/app.dmg", home: home))
        XCTAssertFalse(PathGuard.isSafeToDelete("~/Downloads/app.dmg", home: home))
    }
}

final class FinderTests: XCTestCase {
    func testOutdatedIDEVersionsKeepsNewestPerProduct() {
        let names = ["AndroidStudio2026.1.1", "AndroidStudio2026.1.4", "AndroidStudio2026.2.1",
                     "PyCharm2025.2", "PyCharm2026.2", "WebStorm2026.1", "Chrome", "consentOptions"]
        XCTAssertEqual(Finder.outdatedVersions(names),
                       ["AndroidStudio2026.1.1", "AndroidStudio2026.1.4", "PyCharm2025.2"])
    }

    func testVersionComparisonIsNumeric() {
        XCTAssertEqual(Finder.outdatedVersions(["Rider2026.10", "Rider2026.9"]), ["Rider2026.9"])
    }

    func testSimRuntimeTotal() {
        let dryRun = "Would delete: 4FC67E96-CD4F-4884-8AC2-960B6F04DB9A iOS 26.0"
        let json = """
        {"4FC67E96-CD4F-4884-8AC2-960B6F04DB9A": {"sizeBytes": 8067000161},
         "11111111-2222-3333-4444-555555555555": {"sizeBytes": 999}}
        """
        XCTAssertEqual(SimRuntimes.total(dryRun: dryRun, listJSON: json), 8_067_000_161)
        XCTAssertEqual(SimRuntimes.total(dryRun: "No matching images found to delete", listJSON: json), 0)
    }
}

final class ProjectScannerTests: XCTestCase {
    var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("setal-tests-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func make(_ path: String, file: Bool = false) throws {
        let url = root.appendingPathComponent(path)
        if file {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: Data())
        } else {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    func testFindsArtifactsOnlyNextToTheirMarker() throws {
        try make("web/package.json", file: true)
        try make("web/node_modules/left-pad/node_modules")   // imbriqué : non compté deux fois
        try make("app/pubspec.yaml", file: true)
        try make("app/build")
        try make("app/.dart_tool")
        try make("app/android/settings.gradle", file: true)
        try make("app/android/.gradle")
        try make("app/ios/Podfile", file: true)
        try make("app/ios/Pods")
        try make("notes/build")                              // pas de marqueur : ignoré
        try make("py/.venv/lib/site-packages/pip/build")     // pip : ignoré

        let marker = root.lastPathComponent + "/"
        let found = ProjectScanner.scan(root: root.path).compactMap { artifact in
            artifact.path.range(of: marker).map { String(artifact.path[$0.upperBound...]) }
        }.sorted()
        XCTAssertEqual(found, ["app/.dart_tool", "app/android/.gradle", "app/build",
                               "app/ios/Pods", "web/node_modules"])
    }

    func testRevalidationBeforeDeletion() throws {
        try make("web/package.json", file: true)
        try make("web/node_modules")
        try make("notes/build")
        let home = root.path
        XCTAssertTrue(ProjectScanner.isStillArtifact(root.appendingPathComponent("web/node_modules").path, home: home))
        XCTAssertFalse(ProjectScanner.isStillArtifact(root.appendingPathComponent("notes/build").path, home: home))
        XCTAssertFalse(ProjectScanner.isStillArtifact("/etc/node_modules", home: home))
    }
}

final class ExecutorParsingTests: XCTestCase {
    func testKilobytesTakesLastNumericLine() {
        XCTAssertEqual(Executor.kilobytes("42\n"), 42 * 1024)
        XCTAssertEqual(Executor.kilobytes("==> Auto-updating Homebrew...\n39400\n"), 39400 * 1024)
        XCTAssertNil(Executor.kilobytes("du: no such file"))
    }
}

final class PostgresTestDatabasesTests: XCTestCase {
    func testRecognizesOnlyTestDatabases() {
        for name in ["wassaapp_test", "backend_pro_test-3", "backend_pro_test_adresse_0",
                     "wassaapp_test_lot1812", "api-test-2", "TEST_db"] {
            XCTAssertTrue(PostgresTestDatabases.isTestDatabase(name), name)
        }
        for name in ["postgres", "template1", "wassaapp_development", "contest", "testimonials",
                     "wassaapp_dev_lot3", "app_production", "app_test_development", "keycloak-26-0-5"] {
            XCTAssertFalse(PostgresTestDatabases.isTestDatabase(name), name)
        }
    }

    func testParseKeepsTestDatabasesAndMarksOpenOnes() {
        let output = "wassaapp_test|1000|0\nwassaapp_development|5000|1\napp_test-1|200|2\nbroken line\n"
        XCTAssertEqual(PostgresTestDatabases.parse(output), [
            .init(name: "wassaapp_test", size: 1000, inUse: false),
            .init(name: "app_test-1", size: 200, inUse: true),
        ])
    }

    func testDropScriptSkipsOpenDatabasesAndQuotesNames() {
        let script = PostgresTestDatabases.dropScript(for: [
            .init(name: "app_test-1", size: 1, inUse: false),
            .init(name: "app_test-2", size: 1, inUse: true),
            .init(name: "odd\"_test", size: 1, inUse: false),
            .init(name: "app_development", size: 1, inUse: false),
        ])
        XCTAssertEqual(script, "DROP DATABASE IF EXISTS \"app_test-1\";\nDROP DATABASE IF EXISTS \"odd\"\"_test\";")
    }
}

final class WorktreesTests: XCTestCase {
    func testParsePorcelain() {
        let output = """
        worktree /Users/me/Codes/app
        HEAD aaa
        branch refs/heads/develop

        worktree /Users/me/Codes/app-lot
        HEAD bbb
        branch refs/heads/feature/lot

        worktree /Users/me/Codes/app-detached
        HEAD ccc
        detached
        locked reason

        worktree /Users/me/Codes/gone
        HEAD ddd
        prunable gitdir file points to non-existent location

        """
        let entries = Worktrees.parsePorcelain(output)
        XCTAssertEqual(entries.map(\.path), ["/Users/me/Codes/app", "/Users/me/Codes/app-lot",
                                             "/Users/me/Codes/app-detached", "/Users/me/Codes/gone"])
        XCTAssertEqual(entries[1].branch, "feature/lot")
        XCTAssertEqual(entries[1].head, "bbb")
        XCTAssertNil(entries[2].branch)
        XCTAssertTrue(entries[2].locked)
        XCTAssertTrue(entries[3].prunable)
    }

    func testMainRepositoryFromGitFile() {
        XCTAssertEqual(Worktrees.mainRepository(
            gitdirLine: "gitdir: /Users/me/Codes/app/.git/worktrees/app-lot\n", relativeTo: "/Users/me/Codes/app-lot"),
            "/Users/me/Codes/app")
        XCTAssertEqual(Worktrees.mainRepository(
            gitdirLine: "gitdir: ../app/.git/worktrees/x", relativeTo: "/Users/me/Codes/x"),
            "/Users/me/Codes/app")
        // Sous-module : pas un worktree.
        XCTAssertNil(Worktrees.mainRepository(
            gitdirLine: "gitdir: ../.git/modules/vendor", relativeTo: "/Users/me/Codes/app/vendor"))
    }

    func testRemovesRealMergedWorktreeButNeverTheMainRepository() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("setal-wt-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = root.appendingPathComponent("app").path
        let lot = root.appendingPathComponent("app-lot").path
        let wip = root.appendingPathComponent("app-wip").path
        let setup = """
            set -e; git init -q -b main \(repo) && cd \(repo) \
            && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init \
            && git worktree add -q -b feature/lot \(lot) \
            && git worktree add -q -b feature/wip \(wip) \
            && cd \(wip) && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m wip \
            && echo x > \(wip)/new.txt
            """
        let result = await Shell.run(setup)
        XCTAssertEqual(result.status, 0, result.output)

        let found = Worktrees.repositories(under: root.path)
        XCTAssertEqual(found, [Worktrees.canonical(repo)])
        let worktrees = await Worktrees.list(repository: found[0])
        let byName = Dictionary(uniqueKeysWithValues: worktrees.map { ($0.name, $0) })
        XCTAssertEqual(byName["app-lot"]?.status, .merged(into: "main"))
        XCTAssertEqual(byName["app-lot"]?.isFinished(), false)   // trop récent
        XCTAssertEqual(byName["app-lot"]?.isFinished(now: Date().addingTimeInterval(2 * 86_400)), true)
        XCTAssertEqual(byName["app-wip"]?.status, .dirty(1))
        XCTAssertNil(byName["app"])
        XCTAssertFalse(Worktrees.isRemovable(repo, repository: repo, home: root.path))
        XCTAssertTrue(Worktrees.isRemovable(lot, repository: repo, home: root.path))

        do {
            try await Worktrees.remove(byName["app-lot"]!, deleteMergedBranch: true) { _ in }
            XCTFail("hors du dossier personnel : refusé")
        } catch {}
        try await Worktrees.remove(byName["app-lot"]!, deleteMergedBranch: true, home: root.path) { _ in }
        XCTAssertFalse(FileManager.default.fileExists(atPath: lot))
        let branches = await Shell.run("git -C \(repo) branch --format='%(refname:short)'").output
        XCTAssertFalse(branches.contains("feature/lot"))
        XCTAssertTrue(branches.contains("feature/wip"))
    }
}

final class DevProcessesTests: XCTestCase {
    func testParseElapsed() {
        XCTAssertEqual(DevProcesses.parseElapsed("05:03"), 303)
        XCTAssertEqual(DevProcesses.parseElapsed("02:00:01"), 7201)
        let expected: TimeInterval = 16 * 86_400 + 13 * 3_600 + 12 * 60 + 24
        XCTAssertEqual(DevProcesses.parseElapsed("16-13:12:24"), expected)
        XCTAssertNil(DevProcesses.parseElapsed("abc"))
    }

    func testParsePS() {
        let lines = DevProcesses.parsePS("  412     1 16-13:12:24 /Users/me/.rbenv/versions/3.3.4/bin/ruby-lsp --flag\n bad\n")
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].pid, 412)
        XCTAssertEqual(lines[0].command, "/Users/me/.rbenv/versions/3.3.4/bin/ruby-lsp --flag")
    }

    func testClassify() {
        XCTAssertEqual(DevProcesses.classify("/Users/me/.rbenv/versions/3.3.4/bin/ruby-lsp")?.kind, .languageServer)
        XCTAssertEqual(DevProcesses.classify(
            "/Users/me/.vscode/extensions/redhat.java-1.58.0/jre/bin/java --add-opens=x")?.name, "Java LSP")
        XCTAssertEqual(DevProcesses.classify(
            "/usr/bin/java -cp gradle.jar org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.14")?.kind, .buildDaemon)
        XCTAssertEqual(DevProcesses.classify(
            "/Users/me/.vscode/extensions/redhat.java-1.58.0/jre/bin/java -cp x org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.14")?.kind,
            .buildDaemon)
        XCTAssertEqual(DevProcesses.classify("puma 6.4.2 (tcp://localhost:3000) [wassaapp]")?.kind, .devServer)
        XCTAssertEqual(DevProcesses.classify("/opt/homebrew/opt/postgresql@17/bin/postgres -D /opt/homebrew/var/postgresql@17")?.stop,
                       .brewService("postgresql@17"))
        XCTAssertNil(DevProcesses.classify("postgres: checkpointer"))
        XCTAssertEqual(DevProcesses.classify("/opt/homebrew/opt/redis/bin/redis-server 127.0.0.1:6379")?.stop,
                       .brewService("redis"))
        let vm = "/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine"
        XCTAssertNil(DevProcesses.classify(vm))
        XCTAssertEqual(DevProcesses.classify(vm, dockerDesktop: true)?.stop, .quitApp("com.docker.docker"))
        XCTAssertNil(DevProcesses.classify("/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"))
        XCTAssertNil(DevProcesses.classify("claude --resume"))
        XCTAssertNil(DevProcesses.classify("/usr/bin/invite-helper"))
    }

    func testAppName() {
        XCTAssertEqual(DevProcesses.appName("/Applications/Brave Browser.app/Contents/MacOS/Brave Browser --x"), "Brave Browser")
        XCTAssertNil(DevProcesses.appName("/usr/bin/ruby"))
    }

    func testMemoryStatusIsPlausible() {
        let status = MemoryStatus.current()
        XCTAssertGreaterThan(status.physical, 0)
        XCTAssertGreaterThan(status.used, 0)
        XCTAssertLessThanOrEqual(status.swapUsed, status.swapTotal)
    }
}

final class SandboxTests: XCTestCase {
    func testSandboxedCatalogKeepsOnlyFileActions() {
        let ids = Set(Catalog.available(sandboxed: true).map(\.id))
        XCTAssertTrue(ids.contains("xcode.derived"))
        XCTAssertTrue(ids.contains("android.gradle"), "le pkill d'appoint est omis, la suppression reste")
        for excluded in ["docker.prune", "databases.postgresTest", "packages.npm", "packages.brew"] {
            XCTAssertFalse(ids.contains(excluded), excluded)
        }
        for item in Catalog.available(sandboxed: true) {
            XCTAssertNil(item.availability, item.id)
            XCTAssertFalse(Self.containsCommand(item.action), item.id)
        }
        XCTAssertEqual(Catalog.available(sandboxed: false).count, Catalog.items.count)
    }

    static func containsCommand(_ action: CleanupAction) -> Bool {
        switch action {
        case .shell, .docker, .dropPostgresTestDatabases: true
        case .sequence(let actions): actions.contains(where: containsCommand)
        default: false
        }
    }

    func testParseProcArgs() {
        var bytes: [UInt8] = []
        withUnsafeBytes(of: Int32(3)) { bytes += $0 }
        bytes += Array("/usr/bin/ruby".utf8) + [0, 0, 0]
        bytes += Array("ruby".utf8) + [0] + Array("ruby-lsp".utf8) + [0] + Array("--debug".utf8) + [0]
        bytes += Array("PATH=/usr/bin".utf8) + [0]
        XCTAssertEqual(DevProcesses.parseProcArgs(bytes), "ruby ruby-lsp --debug")
    }

    func testKernelProcessTableFindsThisProcess() {
        let lines = DevProcesses.kernelProcessTable()
        let own = lines.first { $0.pid == getpid() }
        XCTAssertNotNil(own)
        XCTAssertEqual(own?.ppid, getppid())
        XCTAssertGreaterThan(DevProcesses.footprint(getpid()), 0)
    }

    func testRealHome() {
        XCTAssertFalse(PathGuard.home.contains("/Library/Containers/"))
        XCTAssertTrue(PathGuard.home.hasPrefix("/"))
    }
}
