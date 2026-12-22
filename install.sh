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
if [[ ! -s "${ROOT}/plugin.json" || ! -s "${ROOT}/backend/main.lua" ]]; then
    command -v curl >/dev/null 2>&1 || fail "curl is required to download the XPlay Steam installer payload."
    command -v tar >/dev/null 2>&1 || fail "tar is required to unpack the XPlay Steam installer payload."
    log "Downloading the XPlay Steam installer payload."
    curl -fsSL "https://github.com/zarcan007-linux/XPlay-steam/archive/refs/heads/main.tar.gz" -o "${workdir}/xplay-steam.tar.gz" \
        || fail "Could not download the XPlay Steam source archive."
    tar -xzf "${workdir}/xplay-steam.tar.gz" -C "$workdir" \
        || fail "Could not unpack the XPlay Steam source archive."
    ROOT="${workdir}/XPlay-steam-main"
    [[ -s "${ROOT}/plugin.json" && -s "${ROOT}/backend/main.lua" ]] \
        || fail "The downloaded XPlay Steam archive is missing required plugin files."
fi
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
    for cmd in curl; do
        command -v "$cmd" >/dev/null 2>&1 || fail "Millennium is missing and required command '$cmd' is not installed."
    done
    log "Millennium was not detected; installing the latest stable release with its official Linux installer."
    tag="$(curl -fsSL https://api.github.com/repos/SteamClientHomebrew/Millennium/releases/latest \
        | sed -n 's/^[[:space:]]*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
    [[ -n "$tag" ]] || fail "Could not determine the latest stable Millennium release."
    tmp_installer="${workdir}/millennium-install.sh"
    curl -fsSL "https://raw.githubusercontent.com/SteamClientHomebrew/Millennium/${tag}/scripts/install.sh" -o "$tmp_installer"
    bash "$tmp_installer" --yes || fail "Millennium's official installer failed. Review its output and retry."
    [[ -e /usr/lib/millennium/libmillennium_hhx64.so && -e "${STEAM_DIR}/steamrt64/libXtst.so.6" ]] \
        || fail "Millennium's installer returned without creating its runtime files. Review its output."
fi

if ! command -v xodus-cli >/dev/null 2>&1; then
    command -v cargo >/dev/null 2>&1 || fail "xodus-cli is missing and Cargo is not installed. Install Rust/Cargo or install xodus-cli manually."
    command -v protoc >/dev/null 2>&1 || fail "Xodus CLI builds require the Protocol Buffers compiler (protoc). Install it and retry."
    command -v curl >/dev/null 2>&1 || fail "curl is required to download the pinned original Xodus source."
    command -v tar >/dev/null 2>&1 || fail "tar is required to unpack the pinned original Xodus source."
    xodus_revision="4ba69362e263ac065151a8f5a7e6bcbe2865f4e0"
    log "xodus-cli has no published upstream release binary; downloading pinned original Xodus source and building it."
    curl -fsSL "https://github.com/xodus-gaming/xodus/archive/${xodus_revision}.tar.gz" -o "${workdir}/xodus.tar.gz" \
        || fail "Could not download the pinned original Xodus source."
    tar -xzf "${workdir}/xodus.tar.gz" -C "$workdir" \
        || fail "Could not unpack the pinned original Xodus source."
    xodus_source="${workdir}/xodus-${xodus_revision}"
    cargo build --manifest-path "${xodus_source}/Cargo.toml" --release -p xodus-cli \
        || fail "Xodus build failed. Install the native wry/tao development dependencies documented by Xodus, then retry."
    install_dir="${HOME}/.local/bin"
    mkdir -p "$install_dir"
    install -m 0755 "${xodus_source}/target/release/xodus-cli" "${install_dir}/xodus-cli"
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
