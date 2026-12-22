import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, readFileSync, existsSync, rmSync } from "node:fs";
import { resolve } from "node:path";

const exe = resolve("_build/native/debug/build/cmd/cmd" + (process.platform === "win32" ? ".exe" : ""));
const cwd = mkdtempSync(resolve("_build/check-"));
const qemu = process.argv.includes("--qemu");
function run(tool, args, ok = true) {
  const result = spawnSync(tool, args, {cwd, encoding: "utf8"});
  if (result.error) throw result.error;
  assert.equal(result.status, ok ? 0 : 1, args.join(" ") + result.stdout + result.stderr);
  return result.stdout;
}
const cli = (...args) => run(exe, args);
const img = (...args) => run("qemu-img", args);
const file = name => resolve(cwd, name);
const read = name => readFileSync(file(name));
const write = (name, data) => writeFileSync(file(name), data);
function compare(name, expected) {
  const actual = read(name);
  assert.equal(actual.length, expected.length);
  if (!actual.equals(expected)) {
    const i = actual.findIndex((v, i) => v !== expected[i]);
    assert.fail(name + " mismatch at LBA " + Math.floor(i / 512));
  }
}
function reject(...args) {
  run(exe, args, false);
  assert(!existsSync(file(args.at(-1) + ".moonvhd.tmp")));
  assert(!existsSync(file(args.at(-1))));
}
try {
  if (qemu) console.log(img("--version"));
  const raw = Buffer.alloc(16 * 1024 * 1024);
  for (const lba of [0, 7, 8, 4095, 4096, 32767])
    raw.fill(1 + lba % 251, lba * 512, (lba + 1) * 512);
  write("源.raw", raw);
  const patch = Buffer.alloc(1024, 91);
  write("patch.bin", patch);
  const expected = Buffer.from(raw);
  patch.copy(expected, 4095 * 512);
  for (const mode of ["fixed", "dynamic"]) {
    const src = mode + ".vhd", out = mode + "-new.vhd";
    cli(mode, "源.raw", src);
    const before = read(src);
    assert.equal(before.length, mode === "fixed" ? raw.length + 512 : 2560 + 3 * (2097152 + 512));
    cli("raw", src, mode + ".raw");
    compare(mode + ".raw", raw);
    cli("read", src, "4095", "2", mode + ".bin");
    compare(mode + ".bin", raw.subarray(4095 * 512, 4097 * 512));
    cli("patch", src, "4095", "patch.bin", out);
    cli("raw", out, mode + "-new.raw");
    compare(mode + "-new.raw", expected);
    run(exe, ["raw", src, src], false);
    compare(src, before);
    reject("read", src, "32768", "1", "bad.raw");
    reject("patch", src, "32767", "patch.bin", "bad.vhd");
    write("short.vhd", before.subarray(0,-512));
    reject("raw", "short.vhd", "bad.raw");
    if (mode === "dynamic") {
      before.copy(before, 1540, 1536, 1540);
      write("overlap.vhd", before);
      reject("raw", "overlap.vhd", "bad.raw");
    }
    if (qemu) {
      img("convert","-f","raw","-O","vpc","-o","subformat="+mode+",force_size=on","源.raw","ref-"+src);
      cli("raw","ref-"+src,"ref-"+mode+".raw");
      compare("ref-"+mode+".raw",raw);
      for (const [name, want] of [[src, raw],[out, expected]]) {
        img("convert","-f","vpc","-O","raw",name,name+".raw");
        compare(name+".raw",want);
      }
    }
    console.log(mode + ": 32768 sectors verified" + (qemu ? " with QEMU" : " locally"));
  }
} finally {
  rmSync(cwd, { recursive: true, force: true });
}
