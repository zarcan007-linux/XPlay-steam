import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import path from "node:path";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

test("plugin metadata points at the verified Millennium Lua backend", async () => {
    const plugin = JSON.parse(await readFile(path.join(root, "plugin.json"), "utf8"));
    assert.equal(plugin.name, "xplay-steam");
    assert.equal(plugin.backendType, "lua");
    assert.equal(plugin.useBackend, true);
});

test("frontend only exposes implemented Xodus operations", async () => {
    const source = await readFile(path.join(root, "frontend", "index.js"), "utf8");
    assert.match(source, /start_xodus_login/);
    assert.match(source, /install_from_xbox/);
    assert.match(source, /launch_local_game/);
    assert.match(source, /does not add Steam-owned licenses/);
});

test("Windows installer installs only the Gaming Services Store product when missing", async () => {
    const source = await readFile(path.join(root, "install.ps1"), "utf8");
    assert.match(source, /Get-AppxPackage -Name 'Microsoft\.GamingServices'/);
    const installCommands = source.split(/\r?\n/).filter((line) => /& \$Winget\.Source install\b/.test(line));
    assert.deepEqual(installCommands, [
        "    & $Winget.Source install --id 9MWPM2CQNLHN --source msstore --exact --accept-source-agreements --accept-package-agreements"
    ]);
});
