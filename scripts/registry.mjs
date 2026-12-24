import { execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

// Keep the consumer outside the checkout so a local moon.work cannot override the registry.
const cwd = mkdtempSync(join(tmpdir(), "moonvhd-consumer-"));
const moon = (...args) => execFileSync("moon", args, { cwd, stdio: "inherit" });
try {
  writeFileSync(join(cwd, "moon.mod"), 'name = "local/registry_check"\nversion = "0.1.0"\n');
  moon("add", "Ryan-1125/moonvhd@0.3.0");
  writeFileSync(join(cwd, "moon.pkg"), 'import { "Ryan-1125/moonvhd" } for "test"\n');
  copyFileSync(new URL("./registry_test.mbt.txt", import.meta.url), join(cwd, "registry_test.mbt"));
  for (const command of ["check", "build", "test"]) moon(command, "--target", "native");
} finally {
  rmSync(cwd, { recursive: true, force: true });
}
