<p align="center">
  <img src="docs/icon.png" width="128" alt="Setal icon">
</p>

<h1 align="center">Setal</h1>

<p align="center">
  <b>Shrink the “System Data” on your Mac — safely.</b><br>
  A small, open-source macOS app for developers.<br>
  English · Français · Español · Português · Deutsch · Italiano · Nederlands · Русский · Türkçe · العربية · 日本語 · 한국어 · 简体中文 · 繁體中文
</p>

<p align="center">
  <img src="docs/screenshot.png" width="760" alt="Setal window">
</p>

> *Setal* means “to clean, to make clean” in Wolof — a nod to **Set Setal**, the
> movement in which Dakar's youth cleaned up their city in 1990.
> Made by [OKEMAMY](http://okemamy.com/) · [Lire en français](README.fr.md).

## Why

On a developer Mac, **Settings › Storage › System Data** quietly grows past
200 GB. It is not the system: it is Docker's virtual disk, iOS simulators,
Gradle caches, Android emulators, old Xcode runtimes, `node_modules`…

Setal was born from a real cleanup: System Data was at **203 GB** with 34 GB
left. Docker (47 GB), iOS simulators (25 GB), Gradle (18 GB) and Android
emulators (21 GB) were the main culprits. Afterwards: **139 GB free**.

## What it cleans

**System Data tab**

| Area | Items |
|---|---|
| Docker | images, stopped containers and build cache (volumes kept) · unused volumes — Docker Desktop, OrbStack or Colima |
| Xcode & iOS | DerivedData · DeviceSupport symbols · SwiftUI previews · simulator caches · unavailable simulators · outdated / unused simulator runtimes · simulator contents · archives |
| Android & Flutter | Gradle caches and wrapper distributions · Android cache · emulators (AVD) · system images · pub cache |
| Package managers | npm · Yarn Berry · pnpm · bun · Homebrew · uv · Cargo · Go modules · Maven · `~/.cache` tools |
| Editors & IDEs | settings of outdated JetBrains / Android Studio versions · VS Code caches |
| Apps & devices | Electron and Chrome caches · downloaded iOS updates · iPhone/iPad backups · installers in Downloads |
| Databases | PostgreSQL test databases (`app_test`, `app_test-3`, `app_test_<worktree>`…) left by test runs |
| Caches & system | `~/Library/Caches` · `~/Library/Logs` · local Time Machine snapshots · Trash |

**Projects tab** — finds regenerable build folders in your code folder:
`node_modules`, Flutter `build` and `.dart_tool`, Gradle `build` / `.gradle` /
`.cxx`, `Pods`, SwiftPM `.build`, Rust and Maven `target`, `.next`, `.nuxt`,
`.turbo`, `.svelte-kit`, `.parcel-cache`, `.angular`. Projects untouched for
30 days (configurable) are preselected.

**Worktrees tab** — finds the git worktrees of the repositories in your code
folder (including the ones agents create in `.claude/worktrees`) and removes
the finished ones with `git worktree remove`: branch merged into `main`,
`master` or `develop`, no uncommitted change, untouched for 24 hours. Merged
branches can be deleted too, with `git branch -d`.

**Memory tab** — memory used, swap and memory pressure, live; then the
development processes that keep running for nothing: language servers open
for days (Ruby LSP, Java, SourceKit…), Gradle and Kotlin daemons, dev
servers (`bin/dev`, Puma, Vite…), Homebrew databases, Docker Desktop's
virtual machine, Android emulators. Language servers and build daemons
running for more than 24 hours are preselected. The heaviest apps are shown
for information only: Setal never quits them.

## Safety model

Setal deletes things. It is built to make that boring:

- **Scan first.** Nothing is deleted until you press *Clean*. Every item shows
  its size and what happens after deletion.
- **Three risk levels.** *Safe* (pure cache) · *Rebuildable* (downloaded or
  compiled again) · *Data loss* — never preselected, always confirmed.
- **Path guard.** Deletion is only allowed inside `~/Library/…` or a hidden
  folder of your home (`~/.gradle/…`), never a top-level folder itself. Two
  narrow exceptions: emptying `~/.Trash` / `~/.cache`, and moving installers
  from `~/Downloads` *to the Trash*.
- **Your files go to the Trash.** iPhone backups and installers are moved to
  the Trash, not deleted.
- **Project artifacts need proof.** A `build` folder is only listed if its
  ecosystem file sits next to it (`pubspec.yaml`, `build.gradle`…), and this
  is checked again right before deletion. Symlinks are never followed;
  `site-packages` is never touched.
- **Git and PostgreSQL do the deleting.** Worktrees are removed with
  `git worktree remove` (without `--force`: git refuses if anything is
  uncommitted), branches with `git branch -d` (refuses unmerged branches,
  never `main`/`master`/`develop`). Only databases with `test` as a word of
  their name are dropped, never one that is open.
- **Processes are stopped gently.** `SIGTERM` after checking the PID still
  runs the same command; `brew services stop` for Homebrew databases. Setal
  never stops itself, its parents, or an app.
- **Everything is logged.** The Log window lists every command and path.

The rules live in [`PathGuard.swift`](Sources/SetalCore/PathGuard.swift),
[`ProjectScanner.swift`](Sources/SetalCore/ProjectScanner.swift),
[`Worktrees.swift`](Sources/SetalCore/Worktrees.swift),
[`Postgres.swift`](Sources/SetalCore/Postgres.swift) and
[`Memory.swift`](Sources/SetalCore/Memory.swift), and are covered by tests.

## Support Setal

Setal is free and open source. If it saved you some gigabytes, you can
support its development:

<p align="center">
  <a href="https://paypal.me/sybirante"><img src="https://img.shields.io/badge/Donate-PayPal-00457C?logo=paypal&logoColor=white" alt="Donate with PayPal"></a>
</p>

Starring the repository, reporting bugs and suggesting new cleanup targets
help just as much.

## Install

### Download

Grab `Setal-vX.Y.Z.zip` from [Releases](../../releases), unzip, and move
`Setal.app` to `/Applications`.

Releases are signed with a Developer ID and notarized by Apple, so they open
without any warning. Universal binary: Apple Silicon and Intel, macOS 14 or
later.

### Mac App Store edition

Setal is also on the Mac App Store. Apps there must run in Apple's sandbox,
so that edition does less:

| | Download (notarized) | Mac App Store |
|---|---|---|
| Access | everything, right away | asks once for your home folder |
| System Data | all items | items that only delete files: Xcode, Gradle, Android, Yarn, bun, Cargo, Maven, IDEs, caches, logs, backups, installers, Trash |
| Docker, simulators (`simctl`), Homebrew, npm, pnpm, uv, Go, Time Machine, PostgreSQL | yes | no: the sandbox forbids running these tools |
| Projects and Worktrees tabs | yes | yes (with Xcode's `git`) |
| Memory tab | stops processes, shows their real memory | lists them and copies the command to stop them |

Same code, same safety rules: the app detects the sandbox when it starts.
[Privacy policy](PRIVACY.md).

### Build from source

Requires macOS 14+ and Xcode 15+.

```bash
# from a clone of this repository
./build-app.sh --install   # builds build/Setal.app and copies it to ~/Applications
```

## Requirements

Each tab only uses the tools you already have. A missing tool only makes
its items unavailable.

| Feature | Needs |
|---|---|
| Docker items | Docker Desktop, OrbStack or Colima, running |
| Simulators and runtimes | Xcode (`xcrun simctl`) |
| Worktrees tab | `git` (Xcode Command Line Tools) |
| PostgreSQL test databases | `psql` connecting to the local server without a password (Homebrew, Postgres.app) |
| Memory tab | nothing |

## Permissions

Some items (iPhone backups, Trash) live in folders macOS protects. Setal shows
**Allow…** next to them: it opens **System Settings › Privacy & Security ›
Full Disk Access**, where you can enable Setal. Everything else works without it.

When Docker is stopped, macOS may ask whether Setal can access data from other
apps — that is Setal measuring Docker's disk image. You can decline.

## Languages

Setal follows the system language and can be switched in **Setal ›
Settings… (⌘,)**: English, French, Spanish, Portuguese, German, Italian,
Dutch, Russian, Turkish, Arabic (right-to-left), Japanese, Korean,
Simplified and Traditional Chinese. Native speakers are welcome to improve
the translations in `Resources/Localizable.xcstrings`.

## Development

```bash
swift test                    # core tests: path guard, scanners, parsers, catalog,
                              # worktrees (on a real temporary git repo), processes
swift run Setal               # run without bundling (texts stay in French)
./build-app.sh                # build/Setal.app (ad-hoc signed)
SIGN_IDENTITY="Developer ID Application: …" ./build-app.sh
NOTARY_PROFILE=setal ./Scripts/notarize.sh   # notarize + staple → dist/
# or with an App Store Connect API key: ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
./Scripts/sync-strings.sh     # add new strings to the String Catalog
```

```
Sources/SetalCore/   testable logic: catalog, executor, path guard, scanners, shell,
                     worktrees, PostgreSQL, memory and processes
Sources/Setal/       SwiftUI interface: one model and one view per tab
Resources/           Info.plist, Localizable.xcstrings (String Catalog)
Scripts/             icon generator, notarization, App Store upload, string sync
```

### Releasing

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in
   `Resources/Info.plist` and move the *Unreleased* notes of
   [CHANGELOG.md](CHANGELOG.md) under the new version.
2. Tag and push: `git tag v1.2.0 && git push origin main v1.2.0`.
3. The [Release workflow](.github/workflows/release.yml) runs the tests,
   signs with the Developer ID, notarizes and publishes
   `Setal-v1.2.0.zip` on GitHub Releases.
4. Mac App Store: bump `CFBundleVersion` again if needed, then

   ```bash
   STORE_IDENTITY="Apple Distribution: …" \
   STORE_PROFILE=~/.setal/Setal_Mac_App_Store.provisionprofile \
   STORE_INSTALLER="3rd Party Mac Developer Installer: …" \
   ./build-app.sh --store                  # → dist/Setal-1.2.0.pkg
   ASC_KEY_PATH=… ASC_KEY_ID=… ASC_ISSUER_ID=… ./Scripts/upload-app-store.sh
   ```

   `./build-app.sh --store` alone builds an ad-hoc signed sandboxed app to
   try locally.

Adding a cleanup target is usually a single entry in
[`Catalog.swift`](Sources/SetalCore/Catalog.swift). See
[CONTRIBUTING.md](CONTRIBUTING.md).

## Not covered (on purpose)

- System-wide caches in `/Library` or `/private/var` (need admin rights).
- Old Xcode versions in `/Applications` — delete them from Finder.
- Mail and Messages attachments — personal data.

## License

[MIT](LICENSE) © 2026 [OKEMAMY](http://okemamy.com/)
