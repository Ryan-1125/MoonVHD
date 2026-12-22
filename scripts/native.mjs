import { execFileSync } from "node:child_process";
import { accessSync, constants } from "node:fs";
import { resolve } from "node:path";

// Ask Moon for the native artifact. Its suffix and build layout vary by toolchain.
const output = execFileSync("moon", ["run", "cmd", "--target", "native", "--build-only"],
  { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
const [artifact] = JSON.parse(output).artifacts_path;
export const executable = resolve(artifact);
accessSync(executable, constants.X_OK);
