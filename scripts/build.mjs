import { copyFile, mkdir } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const output = path.join(root, ".millennium", "Dist");

await mkdir(output, { recursive: true });
await copyFile(path.join(root, "frontend", "index.js"), path.join(output, "index.js"));
console.log("Prepared Millennium frontend at .millennium/Dist/index.js");
