# XPlay Steam

XPlay Steam is an experimental [Millennium](https://github.com/SteamClientHomebrew/Millennium) plugin that delegates Xbox PC package operations to the original [Xodus](https://github.com/xodus-gaming/xodus) project. It does not use Xodus Nexus, a cloud service, or browser shortcuts.

> **Status: early Linux integration, not a complete Steam library integration.** The current upstream Xodus CLI can sign in, resolve a Windows Desktop package, check package access through Xbox services, stream/extract an MSIXVC package, and run supported local packages through Xodus Wine. This plugin exposes those real CLI operations. Upstream does not yet expose the account, install-progress, cancellation, ownership-type, or Steam-library APIs required for the rest of the requested experience. This project does not claim those features work.

XPlay Steam is unofficial and is not affiliated with Microsoft, Xbox, Valve, or Millennium.

## What works today

- A Millennium quick-access panel with configurable Xodus CLI, Xodus Wine, and install-directory paths.
- Microsoft sign-in delegated to `xodus-cli login`; Xodus retains its own token/keychain handling.
- Local Linux installation delegated to `xodus-cli streaming <product-id> <directory>`. Xodus resolves package metadata and requests the package from Xbox services; access failures are reported by Xodus.
- Local launch delegated to `xodus-cli run <directory> <wine-path> --exe <package-relative-executable>`.
- The UI labels operations as Xbox/Xodus operations and never calls Xbox access a Steam purchase.
- Linux and Windows installer scripts install the plugin into the Millennium plugin directory. The Linux installer uses Millennium's official installer when Millennium is absent and builds Xodus CLI from its upstream source if it is absent.

These are synchronous CLI operations. Xodus progress output is shown after the command exits; it is not live progress.

## Not implemented / known limitations

- No normal Steam library entries, Steam Install/Play button wiring, Store-page **Add from Xbox**, artwork/metadata import, or automatic library synchronization. Millennium's verified plugin APIs do not provide a public Steam library write API.
- No confirmed Xbox profile/account status. Xodus login currently does not reliably distinguish a completed login from a cancelled login.
- No purchased-vs-Game-Pass breakdown, subscription expiry detection, or catalog departure notifications. Xodus package access checks do not expose that classification to this plugin.
- No pause, resume, cancellation, live speed/ETA, update management, uninstall UI, or installation verification API.
- Xodus service is not a general launcher API: its current protobuf route is unimplemented and its XML route currently handles a limited Xbox token request.
- **Linux only for Xbox operations.** Xodus documents Linux builds and its `run` command is Unix-only. The Windows installer can install the Millennium plugin, but XPlay disables Xbox operations there. Windows support is not claimed.
- Xodus Wine is required to run games. It is a separate upstream project and must be installed/configured by the user; this installer does not install or modify Wine/Proton.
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
        └── extracted local MSIXVC package ── Xodus Wine (Linux launch)
```

The UI/backend boundary uses Millennium's current `backendType: "lua"` architecture. The plugin does not copy Xodus or Millennium source code. Xodus remains a separately built and installed GPL-3.0-licensed application; Millennium is MIT-licensed. See their upstream repositories for their complete licenses and notices.

The backend validates product IDs and paths and quotes every command argument before calling Millennium's documented `utils.exec`. It does not read or store Microsoft credentials. Xodus owns authentication, tokens, package resolution, entitlement checks, decryption, and runtime behavior.

## Requirements

### Linux

- 64-bit Linux, Steam, and Millennium for Linux.
- Node.js 20+ only when building from source; the generated frontend is included in the repository.
- Rust/Cargo and Git if `xodus-cli` is not already installed. Building Xodus also requires its documented native development prerequisites for `wry`/`tao`; see [Xodus build instructions](https://github.com/xodus-gaming/xodus#building).
- A compatible Xodus Wine build to launch games. This is not included.
- A Microsoft account with valid access to the selected Xbox PC package.

### Windows

Steam and Millennium can host the plugin, but Xbox operations are disabled because the inspected Xodus project does not document a supported Windows game-install/launch path. The Windows installer is provided for plugin installation and development/inspection only.

### Steam Deck

Steam Deck is Linux-based, but game compatibility, storage layout, Xodus Wine availability, and Steam Runtime behavior have not been verified. It is not currently a supported/verified target.

## Installation

From a checkout, run one of:

```bash
./install.sh
```

```powershell
.\install.ps1
```

The Linux installer detects Steam, invokes Millennium's official Linux installer if needed, builds upstream Xodus CLI if `xodus-cli` is missing, and verifies the plugin files. Xodus's native build dependencies are not installed silently; a failed build reports Cargo's error and leaves the plugin uninstalled. The Windows installer uses the official Millennium release package and installs the plugin, but the Xodus operations remain disabled on Windows.

Restart Steam after installation. In Millennium's desktop quick-access panel, open **XPlay Steam**, set the Xodus CLI and Xodus Wine paths, and save. Use **Open Xodus sign-in** and complete authentication in Xodus's own sign-in window. Confirm the outcome in the displayed CLI output; a zero exit status alone is not proof that login completed.

To attempt an installation, enter the Microsoft Store product ID or content UUID and an absolute Linux destination, then choose **Install via Xodus**. Xodus checks package access with its upstream APIs. The plugin does not assert whether that access came from purchase or Game Pass. To run a package, provide the install directory, configured Xodus Wine path, and the package-relative executable path expected by Xodus.

## Xodus integration

The plugin calls only commands verified in the original Xodus CLI source:

```text
xodus-cli login
xodus-cli streaming <product-id-or-content-id> <destination>
xodus-cli run <destination> <xodus-wine-path> --exe <package-relative-executable>
```

Xodus has no published CLI release assets at the time this project was initialized. If missing, `install.sh` clones the upstream repository and builds `xodus-cli` with Cargo. Alternatively, build it manually following the upstream README. Review upstream requirements and license terms before building or distributing Xodus.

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

The build copies the dependency-free frontend source into Millennium's expected distribution path. Linux CI additionally syntax-checks the Lua backend and shell installer. Windows CI validates the PowerShell installer and frontend bundle. These checks do **not** build or validate Xodus, Microsoft authentication, a Windows game backend, Xodus Wine, or an Xbox game.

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
├── scripts/                 Build and metadata validation scripts
├── tests/                   Node-based metadata/UI contract tests
├── install.sh               Linux installer
├── install.ps1              Windows plugin installer
├── plugin.json              Millennium plugin manifest
└── package.json             Dependency-free Node scripts
```

## Troubleshooting

- **Xodus CLI missing:** install `xodus-cli` from the original Xodus repository. On Linux, the installer attempts a Cargo build and reports native dependency/build failures.
- **Login seems successful but no account is available:** the upstream login command can return success when no token was issued. Check the Xodus CLI's own output and retry there.
- **Package access denied:** verify the Microsoft Store product ID, account access, market availability, and Xodus upstream support. XPlay does not invent or cache entitlements.
- **Launch fails:** verify `.xodus-streaming.msixvc` exists, the executable path matches the package metadata, and the configured Wine binary is the Xodus-compatible runtime. Proton is not replaced or forked by this project.
- **Plugin missing in Steam:** confirm Millennium is active, the plugin is under the Millennium plugins directory, and restart Steam.
- **Install appears frozen:** Xodus CLI does not currently provide this plugin with live progress or cancellation. The operation runs synchronously; do not terminate it unless you accept a potentially incomplete package.

## License and attribution

XPlay Steam's original code is MIT-licensed; see [LICENSE](LICENSE). It calls Xodus as a separate program and does not redistribute Xodus source or binaries. Xodus is GPL-3.0-licensed and Millennium is MIT-licensed; consult their original repositories for notices and terms. Xbox, Microsoft, Steam, Valve, Millennium, and Xodus names and marks belong to their respective owners.
