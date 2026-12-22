import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { closeSync, mkdtempSync, openSync, readFileSync, readSync, rmSync,
  statfsSync, statSync, unlinkSync, writeSync } from "node:fs";
import { resolve } from "node:path";

// Write every input block. A large virtual capacity alone cannot exercise seek64.
const block = 2 ** 21, boundary = 2 ** 32, tail = 3 * 512;
const last = boundary + block, size = last + tail;
const free = statfsSync("_build");
assert(free.bavail * free.bsize >= 10 * 2 ** 30, "need 10 GiB free in _build");
const cli = resolve("_build/native/debug/build/cmd/cmd" + (process.platform === "win32" ? ".exe" : ""));
const img = process.env.QEMU_IMG ? resolve(process.env.QEMU_IMG) : "qemu-img";
const dir = mkdtempSync(resolve("_build/physical-"));
const path = name => resolve(dir, name);
function run(tool, ...args) {
  const r = spawnSync(tool, args, {cwd: dir, encoding: "utf8"});
  if (r.error) throw r.error;
  assert.equal(r.status, 0, args.join(" ") + r.stdout + r.stderr);
  return r.stdout.trim();
}
function at(name, offset, n) {
  const fd = openSync(path(name), "r");
  try {
    const data = Buffer.alloc(n);
    assert.equal(readSync(fd, data, 0, n, offset), n);
    return data;
  } finally { closeSync(fd); }
}
try {
  const qemu = process.argv.includes("--qemu");
  if (qemu) console.log(run(img, "--version"));
  const fd = openSync(path("source.raw"), "wx");
  try {
    const buf = Buffer.alloc(block);
    for (let i = 0; i < size; i += block) {
      const length = Math.min(block, size - i);
      buf.fill(1 + (i / block) % 251);
      buf.writeBigUInt64BE(BigInt(i));
      if (i === last) {
        buf.fill(0xb2, 512, 1024);
        buf.fill(0xc3, 1024, tail);
      }
      assert.equal(writeSync(fd, buf, 0, length, i), length);
    }
  } finally { closeSync(fd); }
  const end = at("source.raw", last, tail);
  assert.equal(end.readBigUInt64BE(), BigInt(last));
  for (const mode of ["fixed", "dynamic"]) {
    const name = mode + ".vhd";
    run(cli, mode, "source.raw", name);
    const bytes = statSync(path(name)).size;
    let physical = last;
    if (mode === "dynamic") {
      const bat = Number(at(name, 512 + 16, 8).readBigUInt64BE());
      const bitmap = at(name, bat + 4 * (last / block), 4).readUInt32BE() * 512;
      assert(bitmap > boundary && bitmap < bytes);
      assert.equal(at(name, bitmap, 1)[0], 0xe0);
      physical = bitmap + 512;
      assert.equal(bytes, physical + block + 512);
    } else {
      assert.equal(bytes, size + 512);
    }
    const footer = at(name, bytes - 512, 512);
    assert.equal(footer.toString("ascii", 0, 8), "conectix");
    assert.equal(footer.readBigUInt64BE(48), BigInt(size));
    assert(at(name, physical, tail).equals(end));
    run(cli, "read", name, "8388607", "4", mode + ".bin");
    assert(readFileSync(path(mode + ".bin")).equals(at("source.raw", boundary - 512, 2048)));
    run(cli, "read", name, String(last / 512 + 1), "2", mode + "-high.bin");
    assert(readFileSync(path(mode + "-high.bin")).equals(end.subarray(512)));
    run(cli, "read", name, "0", "3", mode + "-low.bin");
    assert(readFileSync(path(mode + "-low.bin")).equals(at("source.raw", 0, tail)));
    if (qemu) {
      const info = JSON.parse(run(img, "info", "-f", "vpc", "--output=json", name));
      assert.equal(info["virtual-size"], size);
      console.log(run(img, "compare", "-f", "raw", "-F", "vpc", "source.raw", name));
    }
    console.log(mode + ": bytes=" + bytes + " high marker=" + (physical + 512) + " footer=" + (bytes - 512));
    unlinkSync(path(name));
  }
} finally {
  rmSync(dir, {recursive: true, force: true});
}
