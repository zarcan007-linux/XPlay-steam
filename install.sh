#!/usr/bin/env bash
set -Eeuo pipefail

log() { printf '%s\n' "$*"; }
fail() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

if [[ "$(id -u)" -eq 0 ]]; then
    fail "Run as your Steam user, not as root."
fi
[[ "$(uname -s)" == Linux ]] || fail "This installer targets Linux."
[[ "$(uname -m)" == x86_64 ]] || fail "The inspected Millennium Linux installer supports x86_64 only."

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
STEAM_DIR="${STEAM_DIR:-}"
for candidate in \
    "${STEAM_DIR}" \
    "${HOME}/.steam/steam" \
    "${HOME}/.local/share/Steam" \
    "${HOME}/.var/app/com.valvesoftware.Steam/.local/share/Steam"; do
    if [[ -n "$candidate" && -d "$candidate" ]]; then
        STEAM_DIR="$(readlink -f "$candidate")"
        break
    fi
done
[[ -n "$STEAM_DIR" ]] || fail "Could not detect Steam. Install/run Steam once or set STEAM_DIR."

if [[ ! -e /usr/lib/millennium/libmillennium_hhx64.so && ! -e "${STEAM_DIR}/steamrt64/libXtst.so.6" ]]; then
    for cmd in curl jq; do
        command -v "$cmd" >/dev/null 2>&1 || fail "Millennium is missing and required command '$cmd' is not installed."
    done
    log "Millennium was not detected; installing the latest stable release with its official Linux installer."
    tag="$(curl -fsSL https://api.github.com/repos/SteamClientHomebrew/Millennium/releases/latest | jq -er '.tag_name')"
    tmp_installer="${workdir}/millennium-install.sh"
    curl -fsSL "https://raw.githubusercontent.com/SteamClientHomebrew/Millennium/${tag}/scripts/install.sh" -o "$tmp_installer"
    bash "$tmp_installer" --yes || fail "Millennium's official installer failed. Review its output and retry."
    [[ -e /usr/lib/millennium/libmillennium_hhx64.so && -e "${STEAM_DIR}/steamrt64/libXtst.so.6" ]] \
        || fail "Millennium's installer returned without creating its runtime files. Review its output."
fi

if ! command -v xodus-cli >/dev/null 2>&1; then
    command -v cargo >/dev/null 2>&1 || fail "xodus-cli is missing and Cargo is not installed. Install Rust/Cargo or install xodus-cli manually."
    command -v git >/dev/null 2>&1 || fail "xodus-cli is missing and Git is not installed."
    command -v protoc >/dev/null 2>&1 || fail "Xodus CLI builds require the Protocol Buffers compiler (protoc). Install it and retry."
    log "xodus-cli has no published upstream release binary; building it from the original Xodus repository."
    git clone --depth 1 https://github.com/xodus-gaming/xodus.git "${workdir}/xodus"
    cargo build --manifest-path "${workdir}/xodus/Cargo.toml" --release -p xodus-cli \
        || fail "Xodus build failed. Install the native wry/tao development dependencies documented by Xodus, then retry."
    install_dir="${HOME}/.local/bin"
    mkdir -p "$install_dir"
    install -m 0755 "${workdir}/xodus/target/release/xodus-cli" "${install_dir}/xodus-cli"
    export PATH="${install_dir}:${PATH}"
fi

if command -v node >/dev/null 2>&1; then
    node "${ROOT}/scripts/build.mjs" || fail "Could not build the Millennium frontend bundle."
elif [[ ! -s "${ROOT}/.millennium/Dist/index.js" ]]; then
    fail "Node.js is missing and the generated frontend bundle is unavailable."
fi
plugin_root="${XDG_DATA_HOME:-${HOME}/.local/share}/millennium/plugins"
plugin_dir="${plugin_root}/xplay-steam"
mkdir -p "$plugin_dir"
cp "${ROOT}/plugin.json" "${plugin_dir}/plugin.json"
mkdir -p "${plugin_dir}/backend" "${plugin_dir}/.millennium/Dist"
cp "${ROOT}/backend/main.lua" "${plugin_dir}/backend/main.lua"
cp "${ROOT}/.millennium/Dist/index.js" "${plugin_dir}/.millennium/Dist/index.js"

[[ -s "${plugin_dir}/plugin.json" && -s "${plugin_dir}/backend/main.lua" && -s "${plugin_dir}/.millennium/Dist/index.js" ]] \
    || fail "Plugin verification failed; expected manifest, Lua backend, and frontend bundle."

log "XPlay Steam installed at ${plugin_dir}."
log "Restart Steam. Configure an Xodus Wine executable in the plugin before launching games."
