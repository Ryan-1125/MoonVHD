import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync, readFileSync, rmSync, statSync } from "node:fs";
import { resolve } from "node:path";
import assert from "node:assert/strict";
import { performance } from "node:perf_hooks";

const build = execFileSync("moon", ["run","cmd","--target","native","--release","--build-only"], {encoding:"utf8"});
const exe = resolve(JSON.parse(build).artifacts_path[0]);
const cwd = mkdtempSync(resolve("_build/bench-"));
const path = name => resolve(cwd, name);
const run = (...args) => execFileSync(exe, args, {cwd, encoding:"utf8"});
function measure(label, fn) {
  const samples = [];
  for (let i = 0; i <= 5; i++) {
    const start = performance.now();
    fn(i);
    if (i) samples.push(performance.now() - start);
  }
  samples.sort((a,b) => a-b);
  console.log(label, "median ms", samples[2].toFixed(2), "range", samples[0].toFixed(2), samples[4].toFixed(2));
}
try {
  const block = 2 ** 21;
  const raw = Buffer.alloc(16 * block, 91);
  writeFileSync(path("in.raw"), raw);
  run("dynamic", "in.raw", "in.vhd");
  const disk = readFileSync(path("in.vhd"));
  // Simulate allocated blocks that have been overwritten with zeros.
  for (let i = 1; i < 16; i += 2) {
    const start = disk.readUInt32BE(1536 + 4*i)*512 + 512;
    disk.fill(0, start, start + block);
    raw.fill(0, i*block, (i+1)*block);
  }
  writeFileSync(path("in.vhd"), disk);
  measure("info", () => run("info","in.vhd"));
  measure("check", () => run("check","in.vhd"));
  measure("compact", i => run("compact","in.vhd",i+".vhd"));
  run("raw","5.vhd","out.raw");
  assert(readFileSync(path("out.raw")).equals(raw));
  const size = statSync(path("5.vhd")).size;
  assert(size < disk.length);
  console.log("bytes", disk.length, "->", size);
} finally {
  rmSync(cwd, {recursive:true, force:true});
}
