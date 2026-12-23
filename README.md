# XPlay Steam

XPlay Steam is an experimental [Millennium](https://github.com/SteamClientHomebrew/Millennium) plugin that uses the original [Xodus](https://github.com/xodus-gaming/xodus) project to verify Xbox package access. On Windows, it then submits eligible Microsoft Store product IDs to WinGet's official `msstore` source for Store-managed installation and launches installed applications through their registered Windows app identities. Linux continues to use Xodus package streaming and Xodus Wine.

> **Experimental; real-game deployment is not yet verified.** WinGet's `msstore` implementation calls Windows `AppInstallManager.StartProductInstallAsync` for Store product IDs. XPlay uses that supported Store installation entry point after Xodus verifies Xbox package access. The project has not yet run this flow with an authenticated Windows Xbox account and a real Xbox PC game, so it does not claim that every Xbox product installs or that Gaming Services ran successfully for a specific title.

XPlay Steam is unofficial and is not affiliated with Microsoft, Xbox, Valve, or Millennium.

## What works today

- A Millennium quick-access panel with configurable Xodus CLI, Xodus Wine (Linux), and install-directory paths.
- Microsoft sign-in delegated to `xodus-cli login`; Xodus retains its own token/keychain handling.
- On Windows, non-interactive Xodus verification resolves the Store product to a Windows package, checks Xbox package access, obtains the associated Microsoft game license, and verifies its content key before attempting deployment.
- On Windows, WinGet's `msstore` source submits the product ID to Windows `AppInstallManager` and waits for Store installation to finish. XPlay does not download/extract a second copy of the game.
- On Windows, the plugin can list Start-menu applications with `Get-StartApps` and launch a selected registered app through `explorer.exe shell:AppsFolder\<AppUserModelID>`.
- Local package download and extraction on Linux delegated to `xodus-cli streaming <product-id> <directory>`. Xodus resolves package metadata and requests the package from Xbox services; access failures are reported by Xodus.
- Local launch delegated to `xodus-cli run <directory> <wine-path> --exe <package-relative-executable>`.
- The UI labels operations as Xbox/Xodus operations and never calls Xbox access a Steam purchase.
- Linux and Windows installer scripts install the plugin into the Millennium plugin directory. The Linux installer uses Millennium's official installer when Millennium is absent and builds Xodus CLI from its upstream source if it is absent.

Windows Store installation and Linux Xodus operations are synchronous from the plugin's perspective; progress is shown after the command exits and is not live.

## Not implemented / known limitations

- No normal Steam library entries, Steam Install/Play button wiring, Store-page **Add from Xbox**, artwork/metadata import, or automatic library synchronization. Millennium's verified plugin APIs do not provide a public Steam library write API.
- No confirmed Xbox profile/account status. Xodus login currently does not reliably distinguish a completed login from a cancelled login.
- No purchased-vs-Game-Pass breakdown, subscription expiry detection, or catalog departure notifications. Xodus package access checks do not expose that classification to this plugin.
- No pause, resume, cancellation, live speed/ETA, update management, uninstall UI, or per-product installation verification. WinGet reports its Store operation result, but XPlay does not independently correlate the installed package with the requested product.
- Xodus service is not a general launcher API: its current protobuf route is unimplemented and its XML route currently handles a limited Xbox token request.
- Windows installation requires the product to be available through the Microsoft Store `msstore` source and the Store account to be authorized to install it. Xodus and the Microsoft Store may be signed into different accounts; both checks must succeed.
- The Windows app picker lists installed Start-menu applications generally. The user must select the game after installation; XPlay does not yet map an Xbox Store product ID directly to its resulting AppUserModelID.
- The Windows installer ensures the standalone `Microsoft.GamingServices` package exists, but that check alone is not evidence that a game deployed or launched. Microsoft's public [GDK downloadable-content sample](https://github.com/microsoft/Xbox-GDK-Samples/tree/main/Samples/Live/DownloadableContent) uses XStore/XPackage APIs from a packaged, identified GDK title to install and mount related DLC; it is not a general external game-manager API. XPlay currently relies on Store `AppInstallManager` for product installation instead and has not verified its behavior with a real Xbox game.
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
        ├── Windows: verified Xbox access → WinGet msstore → AppInstallManager
        │                                      └── registered app → AppsFolder launch
        └── Linux: Xodus MSIXVC streaming → Xodus Wine launch
```

The UI/backend boundary uses Millennium's current `backendType: "lua"` architecture. The plugin does not redistribute Xodus or Millennium source code. The Xodus entitlement patch is separately marked GPL-3.0-or-later; Xodus itself remains a separately built GPL-3.0-licensed application, and Millennium is MIT-licensed. See their upstream repositories for complete licenses and notices.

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

Steam and Millennium can host the plugin. The Windows installer checks for the `Microsoft.GamingServices` package and, if missing, installs only Microsoft Store product `9MWPM2CQNLHN` through WinGet's `msstore` source. It does not install Xbox App, Insider Hub, or Game Bar. For a game, XPlay checks Xbox package access with its patched Xodus CLI and then uses WinGet's Store source, which calls `AppInstallManager.StartProductInstallAsync` with the Store product ID. This has not been verified with a real Xbox PC title. If `xodus-cli.exe` is missing or lacks the Xodus `entitlement` command, `install.ps1` builds the patched CLI from pinned original Xodus source and requires Rust/Cargo, `protoc`, the MSVC C++ build tools/Windows SDK, vcpkg, and an internet connection. The installer uses vcpkg to install the `x64-windows-static-md` OpenSSL build dependency.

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

The Linux installer detects Steam, invokes Millennium's official Linux installer if needed, downloads pinned original Xodus source and builds its CLI if `xodus-cli` is missing, and verifies the plugin files. Xodus's native build dependencies are not installed silently; a failed build reports Cargo's error and leaves the plugin uninstalled. The Windows installer installs only Gaming Services from Microsoft's Store if missing, verifies and installs the official Millennium release package, applies the Xodus entitlement patch, builds the CLI if it is missing or lacks the command, installs the OpenSSL build dependency through vcpkg, and verifies the files. Install Rust/Cargo from [rustup.rs](https://rustup.rs), `protoc`, vcpkg, and the required MSVC C++ build tools/Windows SDK before rerunning the installer if any are missing. Windows setup requires `winget` and an available Microsoft Store source.

Restart Steam after installation. In Millennium's desktop quick-access panel, open **XPlay Steam** and use **Open Xodus sign-in** to authenticate in Xodus's own sign-in window. Confirm the outcome in the displayed CLI output; a zero exit status alone is not proof that login completed. On Windows, enter a Microsoft Store product ID and choose **Verify Xbox access and install**. XPlay runs Xodus package/license checks before it invokes WinGet's `msstore` install flow. Afterward, use **Refresh installed apps**, select the installed game, and choose **Launch installed game**. This flow is experimental and has not been verified end-to-end with a real game. On Linux, configure Xodus Wine and a library path to stream and launch supported packages.

Xodus checks package access with its upstream APIs. The plugin does not assert whether that access came from purchase or Game Pass. On Linux, provide the extracted directory, configured Xodus Wine path, and package-relative executable path to launch a supported package.

## Xodus integration

The plugin calls only commands verified in the original Xodus CLI source:

```text
xodus-cli login
xodus-cli entitlement <product-id-or-content-id>
xodus-cli streaming <product-id-or-content-id> <destination>
xodus-cli run <destination> <xodus-wine-path> --exe <package-relative-executable>
```

`scripts/patch-xodus-store-entitlement.ps1` adds a non-interactive `entitlement` command to original Xodus commit `4ba69362e263ac065151a8f5a7e6bcbe2865f4e0`. It resolves a Windows package, asks Xbox services for package access, obtains the Microsoft game license, and confirms that the licensed content key can be unlocked; it does not classify purchase versus Game Pass. Windows deployment itself is delegated to WinGet's Store source and Windows `AppInstallManager`, rather than Xodus file extraction. The patch is GPL-3.0-or-later; the rest of XPlay Steam remains MIT-licensed. Xodus has no published CLI release assets; installers build from source when required. Review upstream build requirements and license terms before building or distributing Xodus.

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

The build copies the dependency-free frontend source into Millennium's expected distribution path. Linux CI syntax-checks the Lua backend and shell installer and runs Linux and simulated-Windows backend command-validation tests. Windows CI parses the installers, applies the Xodus entitlement patch, builds the pinned CLI, and checks its command interface. These checks do **not** validate Microsoft authentication, a real Xbox entitlement, Store game deployment, Gaming Services behavior, or launching a real Xbox game.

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
├── patches/                 GPL-3.0-or-later Xodus entitlement module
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
- **Windows install fails:** confirm the Store product ID, that it is available from WinGet's `msstore` source, and that Microsoft Store is signed in to an account entitled to install it. Xodus and Store account state can differ.
- **Windows game fails to launch:** refresh installed apps, select the game's registered entry, and retry. A successful Store install command has not yet been verified with an Xbox PC game in this project.
- **Plugin missing in Steam:** confirm Millennium is active, the plugin is under the Millennium plugins directory, and restart Steam.
- **Install appears frozen:** Xodus CLI does not currently provide this plugin with live progress or cancellation. The operation runs synchronously; do not terminate it unless you accept a potentially incomplete package.

## License and attribution

XPlay Steam's original code is MIT-licensed; see [LICENSE](LICENSE). It calls Xodus as a separate program and does not redistribute Xodus source or binaries. Xodus is GPL-3.0-licensed and Millennium is MIT-licensed; consult their original repositories for notices and terms. Xbox, Microsoft, Steam, Valve, Millennium, and Xodus names and marks belong to their respective owners.
