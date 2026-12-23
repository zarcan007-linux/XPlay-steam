# XPlay Steam

XPlay Steam is an experimental [Millennium](https://github.com/SteamClientHomebrew/Millennium) plugin that delegates Xbox PC package operations to the original [Xodus](https://github.com/xodus-gaming/xodus) project. It does not use Xodus Nexus, a cloud service, or browser shortcuts.

> **Not a complete or supported Xbox-game installation solution.** Windows XPlay currently downloads Xbox package files through Xodus and can attempt an entitlement-checked direct launch. It does not install/register the game through Microsoft's supported Gaming Services deployment flow. The Windows run patch is compile-checked on CI, but no real Xbox account/game has been installed and launched through this plugin.

XPlay Steam is unofficial and is not affiliated with Microsoft, Xbox, Valve, or Millennium.

## What works today

- A Millennium quick-access panel with configurable Xodus CLI, Xodus Wine (Linux), and install-directory paths.
- Microsoft sign-in delegated to `xodus-cli login`; Xodus retains its own token/keychain handling.
- Local package download and extraction on Linux and Windows delegated to `xodus-cli streaming <product-id> <directory>`. Xodus resolves package metadata and requests the package from Xbox services; access failures are reported by Xodus.
- Local launch delegated to `xodus-cli run <directory> <wine-path> --exe <package-relative-executable>`.
- Experimental Windows launch support decrypts encrypted package files using the license obtained by Xodus, writes those files to the selected local game directory, and starts the chosen executable. It does not bypass Xodus entitlement checks.
- The UI labels operations as Xbox/Xodus operations and never calls Xbox access a Steam purchase.
- Linux and Windows installer scripts install the plugin into the Millennium plugin directory. The Linux installer uses Millennium's official installer when Millennium is absent and builds Xodus CLI from its upstream source if it is absent.

These are synchronous CLI operations. Xodus progress output is shown after the command exits; it is not live progress. After streaming, the backend also checks for Xodus's `.xodus-streaming.msixvc` completion metadata instead of trusting the CLI exit code alone.

## Not implemented / known limitations

- No normal Steam library entries, Steam Install/Play button wiring, Store-page **Add from Xbox**, artwork/metadata import, or automatic library synchronization. Millennium's verified plugin APIs do not provide a public Steam library write API.
- No confirmed Xbox profile/account status. Xodus login currently does not reliably distinguish a completed login from a cancelled login.
- No purchased-vs-Game-Pass breakdown, subscription expiry detection, or catalog departure notifications. Xodus package access checks do not expose that classification to this plugin.
- No pause, resume, cancellation, live speed/ETA, update management, uninstall UI, or installation verification API.
- Xodus service is not a general launcher API: its current protobuf route is unimplemented and its XML route currently handles a limited Xbox token request.
- Windows Xodus sign-in, download/extraction, and experimental native executable launching are available when the patched CLI is built. Windows package registration/AppX identity is not implemented. Direct launch can fail for games that require package identity, Gaming Services registration, or other Xbox app runtime setup.
- Installing the standalone `Microsoft.GamingServices` Store package is not equivalent to installing a game with Gaming Services. Microsoft's public [GDK downloadable-content sample](https://github.com/microsoft/Xbox-GDK-Samples/tree/main/Samples/Live/DownloadableContent) uses XStore/XPackage APIs from a packaged, identified GDK title to install and mount related DLC; it is not a public API for an external Steam plugin to install arbitrary Xbox Store games. XPlay does not claim that flow is integrated.
- Xodus Wine is required to run Linux games. It is a separate upstream project and must be installed/configured by the user; this installer does not install or modify Wine/Proton.
- Game compatibility depends on Xodus, its MSIXVC support, Xodus Wine, and the individual game. No DRM or entitlement bypass is implemented.

## Architecture

```text
Millennium Steam UI (frontend/index.js)
        │ Millennium.callServerMethod
        ▼
Millennium Lua backend (backend/main.lua)
        │ validated, shell-quoted CLI invocation
        ▼
Original Xodus CLI ── Microsoft Store / Xbox licensing APIs
        │
        ├── extracted local MSIXVC package ── Xodus Wine (Linux launch)
        └── entitled package-file decryption ── native Windows process (experimental)
```

The UI/backend boundary uses Millennium's current `backendType: "lua"` architecture. The plugin does not redistribute Xodus or Millennium source code. The Windows run patch is separately marked GPL-3.0-or-later; Xodus itself remains a separately built GPL-3.0-licensed application, and Millennium is MIT-licensed. See their upstream repositories for complete licenses and notices.

The backend validates product IDs and paths and quotes every command argument before calling Millennium's documented `utils.exec`. It does not read or store Microsoft credentials. Xodus owns authentication, tokens, package resolution, entitlement checks, decryption, and runtime behavior.

## Requirements

### Linux

- 64-bit Linux, Steam, and Millennium for Linux.
- Node.js 20+ only when building from source; the generated frontend is included in the repository.
- Rust/Cargo if `xodus-cli` is not already installed. Building Xodus also requires its documented native development prerequisites for `wry`/`tao`; see [Xodus build instructions](https://github.com/xodus-gaming/xodus#building).
- The Protocol Buffers compiler (`protoc`) if Xodus CLI must be built from source.
- A compatible Xodus Wine build to launch games. This is not included.
- A Microsoft account with valid access to the selected Xbox PC package.

### Windows

Steam and Millennium can host the plugin. The Windows installer checks for the `Microsoft.GamingServices` package and, if missing, installs only Microsoft Store product `9MWPM2CQNLHN` through `winget`'s `msstore` source. It does not install Xbox App, Insider Hub, or Game Bar. This installs the actual Gaming Services app package, but XPlay does not use a supported Gaming Services game-install/registration API: Xodus downloads package files and the experimental run path decrypts entitled files before directly starting an executable. This does not register a game with Windows or create AppX package identity, and has not been verified with a real Xbox game. If `xodus-cli.exe` is missing or predates the Windows run patch, `install.ps1` builds the patched CLI from pinned original Xodus source and requires Rust/Cargo, `protoc`, the MSVC C++ build tools/Windows SDK, vcpkg, and an internet connection. The installer uses vcpkg to install the `x64-windows-static-md` OpenSSL build dependency.

### Steam Deck

Steam Deck is Linux-based, but game compatibility, storage layout, Xodus Wine availability, and Steam Runtime behavior have not been verified. It is not currently a supported/verified target.

## Installation

Download and run only the installer for the platform:

```bash
./install.sh
```

```powershell
.\install.ps1
```

Each installer also works when downloaded by itself: it fetches the project payload over HTTPS if it is not next to the repository files. Neither installer requires GitHub CLI (`gh`); `gh` is only used by the repository's release-preparation workflow on GitHub Actions.

The Linux installer detects Steam, invokes Millennium's official Linux installer if needed, downloads pinned original Xodus source and builds its CLI if `xodus-cli` is missing, and verifies the plugin files. Xodus's native build dependencies are not installed silently; a failed build reports Cargo's error and leaves the plugin uninstalled. The Windows installer installs only Gaming Services from Microsoft's Store if missing, verifies and installs the official Millennium release package, applies the XPlay Windows run patch to the pinned Xodus source, builds the CLI if it is missing or lacks the patch, installs the OpenSSL build dependency through vcpkg, and verifies the files. Install Rust/Cargo from [rustup.rs](https://rustup.rs), `protoc`, vcpkg, and the required MSVC C++ build tools/Windows SDK before rerunning the installer if any are missing. Windows setup requires `winget` and an available Microsoft Store source.

Restart Steam after installation. In Millennium's desktop quick-access panel, open **XPlay Steam** and use **Open Xodus sign-in** to complete authentication in Xodus's own sign-in window. Confirm the outcome in the displayed CLI output; a zero exit status alone is not proof that login completed. On Windows, enter a Store product ID and an absolute destination such as `C:\XboxGames\Example`, then use **Download and extract via Xodus**. For a compatible game, provide its package-relative `.exe` path and use **Launch via Xodus**; the launch command decrypts protected package files from the licensed package into the selected directory. This is experimental and does not create Windows package registration. On Linux, configure Xodus Wine to launch supported packages.

Xodus checks package access with its upstream APIs. The plugin does not assert whether that access came from purchase or Game Pass. On Linux, provide the extracted directory, configured Xodus Wine path, and package-relative executable path to launch a supported package.

## Xodus integration

The plugin calls only commands verified in the original Xodus CLI source:

```text
xodus-cli login
xodus-cli streaming <product-id-or-content-id> <destination>
xodus-cli run <destination> <xodus-wine-path> --exe <package-relative-executable>
xodus-cli.exe run <destination> --exe <package-relative-executable>
```

The upstream `run` subcommand is Unix-only. `scripts/patch-xodus-windows-run.ps1` adds a Windows-native run path to original Xodus commit `4ba69362e263ac065151a8f5a7e6bcbe2865f4e0`. It calls Xodus's entitlement API, decrypts package files marked encrypted into the selected game directory, and starts the requested executable. The patch is GPL-3.0-or-later; the rest of XPlay Steam remains MIT-licensed. This path is not a Gaming Services game install: it does not register the game with Windows or supply AppX identity/runtime services. Microsoft's public GDK install/mount examples are for packages related to a packaged GDK title, not a general external game-manager API. Xodus has no published CLI release assets; both installers download upstream source and build with Cargo when required. Review upstream build requirements and license terms before building or distributing Xodus.

The `streaming` command extracts package files and keeps `.xodus-streaming.msixvc` metadata. It is an actual local package operation, not a cloud stream. Xodus currently exposes terminal progress only, so the plugin waits synchronously and displays output when the process exits.

## Millennium integration

This is a loose-files Millennium plugin with `plugin.json`, a `backend/main.lua` module, and a frontend bundle in `.millennium/Dist/index.js`. The backend uses Millennium's current Lua plugin interface and `Millennium.callServerMethod`. Python backends are not used; the inspected Millennium source explicitly skips them.

## Build and test

```bash
npm ci
npm run lint
npm test
npm run build
```

The build copies the dependency-free frontend source into Millennium's expected distribution path. Linux CI syntax-checks the Lua backend and shell installer and runs both Linux and simulated-Windows backend command-validation tests. Windows CI parses the installers, applies the Xodus Windows-run patch, builds the pinned CLI, and checks its run-command interface. These checks do **not** validate Microsoft authentication, a real Xbox entitlement, Gaming Services game installation/registration, or launching a real Xbox game.

## GitHub Actions

- **CI** runs metadata/lint checks, tests, and plugin build verification on Linux and Windows for pushes, pull requests, version tags, and manual dispatch.
- **Security** runs CodeQL for JavaScript and checks dependencies on pull requests; it also runs weekly and on pushes.
- **Release preparation** creates a draft release with generated notes for version tags or a manually selected existing tag. It intentionally uploads no binaries because no XPlay installer artifact has been built and tested.

## Project structure

```text
.
├── .github/workflows/       CI, security, and draft-release workflows
├── backend/main.lua         Millennium Lua backend; invokes verified Xodus CLI commands
├── frontend/index.js        Millennium quick-access UI
├── .millennium/Dist/        Generated, installable frontend bundle
├── scripts/                 Build, metadata validation, and Xodus patch scripts
├── patches/                 GPL-3.0-or-later Windows Xodus run module
├── tests/                   Node and Lua backend command-validation tests
├── install.sh               Linux installer
├── install.ps1              Windows plugin installer
├── plugin.json              Millennium plugin manifest
└── package.json             Dependency-free Node scripts
```

## Troubleshooting

- **Xodus CLI missing:** on Linux, install Rust/Cargo, `protoc`, and the native dependencies documented by Xodus, then rerun the installer. On Windows, install Rust/Cargo, `protoc`, vcpkg, and the MSVC C++ build tools/Windows SDK; `install.ps1` installs OpenSSL via vcpkg and builds the pinned original Xodus source.
- **Login seems successful but no account is available:** the upstream login command can return success when no token was issued. Check the Xodus CLI's own output and retry there.
- **Package access denied:** verify the Microsoft Store product ID, account access, market availability, and Xodus upstream support. XPlay does not invent or cache entitlements.
- **Launch fails:** verify `.xodus-streaming.msixvc` exists, the executable path matches the package metadata, and the configured Wine binary is the Xodus-compatible runtime. Proton is not replaced or forked by this project.
- **Windows game fails to launch:** verify the selected package-relative executable path. Some games require Windows package identity or Gaming Services registration, which this experimental direct-launch path does not provide.
- **Plugin missing in Steam:** confirm Millennium is active, the plugin is under the Millennium plugins directory, and restart Steam.
- **Install appears frozen:** Xodus CLI does not currently provide this plugin with live progress or cancellation. The operation runs synchronously; do not terminate it unless you accept a potentially incomplete package.

## License and attribution

XPlay Steam's original code is MIT-licensed; see [LICENSE](LICENSE). It calls Xodus as a separate program and does not redistribute Xodus source or binaries. Xodus is GPL-3.0-licensed and Millennium is MIT-licensed; consult their original repositories for notices and terms. Xbox, Microsoft, Steam, Valve, Millennium, and Xodus names and marks belong to their respective owners.
