import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const manifest = JSON.parse(await readFile(path.join(root, "plugin.json"), "utf8"));
const packageJson = JSON.parse(await readFile(path.join(root, "package.json"), "utf8"));

if (manifest.name !== packageJson.name) {
	throw new Error("plugin.json and package.json names must match");
}
if (manifest.backendType !== "lua" || manifest.useBackend !== true) {
	throw new Error("Millennium requires this backend to use backendType=lua");
}
if (!/^v?\d+\.\d+\.\d+$/.test(manifest.version)) {
	throw new Error(`Invalid plugin version: ${manifest.version}`);
}

console.log("Plugin metadata is valid.");
