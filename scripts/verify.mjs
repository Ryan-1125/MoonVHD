import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, readFileSync, existsSync, rmSync } from "node:fs";
import { resolve } from "node:path";

import { executable as exe } from "./native.mjs";
const cwd = mkdtempSync(resolve("_build/check-"));
const qemuIO = process.argv.includes("--qemu-io");
const qemu = qemuIO || process.argv.includes("--qemu");
function run(tool, args, ok = true) {
  const result = spawnSync(tool, args, {cwd, encoding: "utf8"});
  if (result.error) throw result.error;
  assert.equal(result.status, ok ? 0 : 1, args.join(" ") + result.stdout + result.stderr);
  return result.stdout;
}
const cli = (...args) => run(exe, args);
const qemuExe = process.env.QEMU_IMG ? resolve(process.env.QEMU_IMG) : "qemu-img";
const img = (...args) => run(qemuExe, args);

function virtualSize(name) {
  const info = JSON.parse(img("info", "-f", "vpc", "--output=json", name));
  assert.equal(info.format, "vpc");
  return info["virtual-size"];
}

function qemuDecode(name, expected) {
  assert.equal(virtualSize(name), expected.length, name + " virtual size");
  img("convert", "-f", "vpc", "-O", "raw", name, name + ".raw");
  compare(name + ".raw", expected);
}

function checkQemu(mode, src, out, raw, expected) {
  const ref = "ref-" + src;
  img("convert", "-f", "raw", "-O", "vpc", "-o",
      "subformat=" + mode + ",force_size=on", "源.raw", ref);
  assert.equal(virtualSize(ref), raw.length);
  cli("raw", ref, ref + ".decoded");
  compare(ref + ".decoded", raw);
  qemuDecode(src, raw);
  qemuDecode(out, expected);

  // Exercise the whole QEMU -> MoonVHD patch -> QEMU chain.
  const original = read(ref);
  cli("patch", ref, "4095", "patch.bin", "patched-" + ref);
  compare(ref, original);
  qemuDecode("patched-" + ref, expected);
  const broken = Buffer.from(original);
  broken[broken.length - 512 + 64] ^= 1;
  write("broken-" + ref, broken);
  reject("raw", "broken-" + ref, "invalid.raw");

  // A single sector in the final block. QEMU may round up to a CHS boundary.
  const tail = Buffer.alloc(4097 * 512);
  tail.fill(0xa5, tail.length - 512);
  const base = "tail-" + mode;
  write(base + ".raw", tail);
  cli(mode, base + ".raw", base + ".vhd");
  qemuDecode(base + ".vhd", tail);
  for (const force of [true, false]) {
    const name = base + (force ? "-exact.vhd" : "-chs.vhd");
    img("convert", "-f", "raw", "-O", "vpc", "-o",
        "subformat=" + mode + (force ? ",force_size=on" : ""), base + ".raw", name);
    const size = virtualSize(name);
    assert(size >= tail.length && size <= tail.length + 68 * 512 && size % 512 === 0);
    if (force) assert.equal(size, tail.length);
    const padded = Buffer.alloc(size);
    tail.copy(padded);
    cli("raw", name, name + ".decoded");
    compare(name + ".decoded", padded);
    qemuDecode(name, padded);
    console.log(name + ": 4097 -> " + size / 512 + " sectors verified");
  }
}

function largeSparse() {
  const size = 5 * 1024 ** 3;
  img("create", "-f", "vpc", "-o", "subformat=dynamic,force_size=on", "large.vhd", "5G");
  assert.equal(virtualSize("large.vhd"), size);
  assert.equal(JSON.parse(cli("info", "large.vhd")).virtual_size, size);
  cli("compact", "large.vhd", "empty.vhd");
  assert.equal(virtualSize("empty.vhd"), size);
  assert.equal(JSON.parse(cli("info", "empty.vhd")).allocated_blocks, 0);
  for (const lba of [8388608, size / 512 - 1]) {
    cli("read", "large.vhd", String(lba), "1", lba + ".bin");
    compare(lba + ".bin", Buffer.alloc(512));
  }
  if (qemuIO) {
    const io = process.env.QEMU_IO ? resolve(process.env.QEMU_IO) : "qemu-io";
    const marks = [[8388608, 0xa7], [size / 512 - 1, 0x6d]];
    const commands = marks.flatMap(([lba, value]) =>
      ["-c", "write -P " + value + " " + lba * 512 + " 512"]);
    run(io, ["-f", "vpc", ...commands, "large.vhd"]);
    for (const [lba, value] of marks) {
      cli("read", "large.vhd", String(lba - 1), "2", lba + "-written.bin");
      compare(lba + "-written.bin", Buffer.alloc(1024).fill(value, 512));
    }
    cli("read", "large.vhd", "0", "1", "first.bin");
    compare("first.bin", Buffer.alloc(512));
    console.log("qemu-io: nonzero markers above 32-bit byte offsets verified");
  }
  reject("read", "large.vhd", String(size / 512), "1", "past-end.bin");
  console.log("5 GiB sparse VHD: 4 GiB offset, last sector and EOF verified");
}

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
// Rearrange the 16 MiB fixture independently of the MoonBit encoder.
// H = sparse header, B = sector-padded BAT, D = bitmaps and payloads.
function layoutTests(src, raw, patched) {
  function seal(record, field) {
    record.writeUInt32BE(0, field);
    record.writeUInt32BE(~record.reduce((sum, byte) => sum + byte, 0) >>> 0, field);
  }
  for (const order of ["BHD", "BDH", "HDB", "DBH", "DHB", "HBD"]) {
    const footer = Buffer.from(src.subarray(-512));
    const parts = {
      H: Buffer.from(src.subarray(512, 1536)),
      B: Buffer.from(src.subarray(1536, 2048)),
      D: src.subarray(2048, -512),
    };
    let pos = 512;
    const offsets = {};
    for (const key of order) {
      offsets[key] = pos;
      pos += parts[key].length;
    }
    footer.writeBigUInt64BE(BigInt(offsets.H), 16);
    seal(footer, 64);
    parts.H.writeBigUInt64BE(BigInt(offsets.B), 16);
    seal(parts.H, 36);
    for (let i = 0; i < 8; i++) {
      const sector = parts.B.readUInt32BE(i * 4);
      if (sector !== 0xffffffff) parts.B.writeUInt32BE(sector + offsets.D / 512 - 4, i * 4);
    }
    const name = order + ".vhd";
    write(name, Buffer.concat([footer, ...Array.from(order, key => parts[key]), footer]));
    if (qemu) qemuDecode(name, raw);
    assert.equal(cli("check", name).trim(), "OK");
    cli("raw", name, order + ".raw");
    compare(order + ".raw", raw);
    if (order === "BHD") {
      cli("patch", name, "4095", "patch.bin", "layout-patch.vhd");
      cli("compact", "layout-patch.vhd", "layout-compact.vhd");
      cli("raw", "layout-compact.vhd", "layout-final.raw");
      compare("layout-final.raw", patched);
      if (qemu) qemuDecode("layout-compact.vhd", patched);
    }
    console.log(order, "header", offsets.H, "BAT", offsets.B, "data", offsets.D, "verified");
  }
}

function damageTests(original) {
  function damage(name, change) {
    const bad = Buffer.from(original);
    change(bad);
    write(name + ".vhd", bad);
    reject("raw", name + ".vhd", "bad.raw");
    compare(name + ".vhd", bad);
  }
  // Recompute checksum to reach structural validation rather than checksum rejection.
  function header(name, edit) {
    damage(name, data => {
      const h = data.subarray(512, 1536);
      edit(h);
      h.writeUInt32BE(0, 36);
      h.writeUInt32BE(~h.reduce((a, b) => a + b, 0) >>> 0, 36);
    });
  }
  header("unaligned", h => h.writeBigUInt64BE(1537n, 16));
  header("oversized", h => h.writeUInt32BE(0xffffffff, 28));
  header("block-size", h => h.writeUInt32BE(1536, 32));
  header("short-table", h => h.writeUInt32BE(7, 28));
  damage("overlap", b => b.copy(b, 1540, 1536, 1540));
  damage("metadata", b => b.writeUInt32BE(3, 1536));
  damage("outside", b => b.writeUInt32BE(0xfffffffe, 1536));
  damage("footer-copy", b => { b[68] ^= 1; });
  // This fails after 14 MiB have already been exported. No partial output may survive.
  damage("late", b => {
    const lastBitmap = b.readUInt32BE(1536 + 7 * 4) * 512;
    b[lastBitmap + 511] &= 0xfe;
  });
  reject("patch", "late.vhd", "0", "patch.bin", "late-out.vhd");
}

function outputTests(src, original) {
  const sentinel = Buffer.from("retain me");
  write("busy.raw.moonvhd.tmp", sentinel);
  run(exe, ["raw", src, "busy.raw"], false);
  compare("busy.raw.moonvhd.tmp", sentinel);
  assert(!existsSync(file("busy.raw")));
  write("existing.raw", sentinel);
  run(exe, ["raw", src, "existing.raw"], false);
  compare("existing.raw", sentinel);
  assert(!existsSync(file("existing.raw.moonvhd.tmp")));
  write("odd.bin", Buffer.alloc(513));
  reject("patch", src, "0", "odd.bin", "odd.vhd");
  if (process.platform === "linux") {
    // Limit just this child's output to 1 MiB and turn SIGXFSZ into an I/O error.
    run("bash", ["-c", 'trap "" XFSZ; ulimit -f 1024 || exit 2; exec "$@"',
        "limit", exe, "raw", src, "limited.raw"], false);
    assert(!existsSync(file("limited.raw")));
    assert(!existsSync(file("limited.raw.moonvhd.tmp")));
  }
  compare(src, original);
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
    const meta = JSON.parse(cli("info", src));
    assert.equal(meta.format, mode);
    assert.equal(meta.virtual_size, raw.length);
    assert.equal(meta.file_size, before.length);
    assert.equal(meta.uuid.replaceAll("-", ""), before.subarray(-444,-428).toString("hex"));
    assert.equal(cli("check", src).trim(), "OK");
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
    const converted = mode + "-converted.vhd";
    const target = mode === "fixed" ? "dynamic" : "fixed";
    cli("convert", src, target, converted);
    assert.equal(JSON.parse(cli("info", converted)).format, target);
    assert.equal(cli("compare", src, converted).trim(), "identical");
    assert.equal(cli("compare", src, out).trim(), "first difference at LBA 4095");
    const larger = mode + "-expanded.vhd";
    cli("expand", src, "32769", larger);
    assert.equal(cli("compare", src, larger).trim(), "first difference at LBA 32768");
    cli("read", larger, "32768", "1", mode + "-tail.bin");
    compare(mode + "-tail.bin", Buffer.alloc(512));
    reject("expand", src, "32767", "shrink.vhd");
    if (qemu) {
      qemuDecode(converted, raw);
      qemuDecode(larger, Buffer.concat([raw, Buffer.alloc(512)]));
    }
    outputTests(src, before);
    if (mode === "dynamic") {
      layoutTests(before, raw, expected);
      damageTests(before);
    }
    if (qemu) checkQemu(mode, src, out, raw, expected);
    console.log(mode + ": 32768 sectors verified" + (qemu ? " with QEMU" : " locally"));
  }
  run(exe, ["check", "late.vhd"], false);
  reject("compact", "late.vhd", "invalid.vhd");
  reject("compact", "fixed.vhd", "invalid.vhd");
  if (qemu) {
    img("convert", "-S", "0", "-f", "raw", "-O", "vpc", "-o",
        "subformat=dynamic,force_size=on", "源.raw", "dense.vhd");
    const before = read("dense.vhd");
    const info = JSON.parse(cli("info", "dense.vhd"));
    assert.equal(info.allocated_blocks, 8);
    assert.equal(info.virtual_size, virtualSize("dense.vhd"));
    assert.equal(cli("check", "dense.vhd").trim(), "OK");
    cli("compact", "dense.vhd", "small.vhd");
    const after = JSON.parse(cli("info", "small.vhd"));
    assert.equal(after.allocated_blocks, 3);
    assert.notEqual(after.uuid, info.uuid);
    assert(after.file_size < info.file_size);
    compare("dense.vhd", before);
    qemuDecode("small.vhd", raw);
    img("compare", "-f", "vpc", "-F", "vpc", "dense.vhd", "small.vhd");
    console.log("compact verified:", info.file_size, "->", after.file_size);
    largeSparse();
  }
} finally {
  rmSync(cwd, { recursive: true, force: true });
}
