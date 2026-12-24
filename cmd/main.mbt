///|
#borrow(path)
extern "C" fn open_file(slot : Int32, path : Bytes) -> Int64 = "mv_open"

///|
#borrow(buf)
extern "C" fn read_file(
  slot : Int32,
  offset : Int64,
  buf : FixedArray[Byte],
  n : Int32,
) -> Int32 = "mv_read"

///|
#borrow(buf)
extern "C" fn write_file(offset : Int64, buf : Bytes, n : Int32) -> Int32 = "mv_write"

///|
extern "C" fn length() -> Int64 = "mv_length"

///|
#borrow(tmp, dest)
extern "C" fn finish(tmp : Bytes, dest : Bytes, publish : Int32) -> Int32 = "mv_finish"

///|
extern "C" fn fail_exit() -> Unit = "mv_fail"

///|
fn path(s : String) -> Bytes {
  @utf8.encode(s + "\u0000")
}

///|
fn load(slot : Int32, offset : Int64, n : Int32) -> Bytes raise {
  let buf : FixedArray[Byte] = FixedArray::make(n, 0)
  guard read_file(slot, offset, buf, n) == 1 else { fail("read failed") }
  Bytes::from_array(buf)
}

///|
fn save(offset : Int64, data : Bytes) -> Unit raise {
  guard write_file(offset, data, data.length()) == 1 else {
    fail("write failed")
  }
}

///|
fn decimal(s : String) -> Int64 raise {
  guard s.length() > 0 && s.length() <= 12 else { fail("invalid number") }
  let mut n = 0L
  for c in s {
    guard c >= '0' && c <= '9' else { fail("expected decimal") }
    n = n * 10 + c.to_int().to_int64() - 48
  }
  n
}

///|
fn convert(a : Array[String], size : Int64) -> Int64 raise {
  let source = (p, n) => load(0, p, n)
  let op = a[1]
  if op == "fixed" || op == "dynamic" {
    return @moonvhd.create_disk(
      size,
      if op == "fixed" {
        Fixed
      } else {
        Dynamic
      },
      source,
      save,
    )
  }
  let disk = @moonvhd.open_disk(size, source)
  if op == "expand" {
    return disk.expand(decimal(a[3]) * 512, save)
  }
  if op == "convert" {
    return disk.convert(if a[3] == "fixed" { Fixed } else { Dynamic }, save)
  }
  if op == "compact" {
    return disk.compact(save)
  }
  if op == "patch" {
    let n = open_file(1, path(a[4]))
    guard n > 0 && n <= 16777216 else {
      fail("patch file missing, empty or over 16 MiB")
    }
    return disk.write_sectors(decimal(a[3]), load(1, 0, n.to_int()), save)
  }
  let lba = if op == "read" { decimal(a[3]) } else { 0L }
  let count = if op == "read" { decimal(a[4]) } else { disk.size / 512 }
  guard count > 0 && lba + count <= disk.size / 512 else {
    fail("invalid sector range")
  }
  let mut done = 0L
  while done < count {
    let n = (count - done).min(4096)
    save(done * 512, disk.read_sectors(lba + done, n.to_int()))
    done += n
  }
  count * 512
}

///|
fn run(a : Array[String]) -> Unit raise {
  let inspect = a.length() == 3 && ["info", "check"].contains(a[1])
  let compare = a.length() == 4 && a[1] == "compare"
  guard inspect ||
    compare ||
    (
      a.length() == 5 &&
      (
        a[1] == "expand" ||
        (a[1] == "convert" && ["fixed", "dynamic"].contains(a[3]))
      )
    ) ||
    (a.length() == 4 && ["fixed", "dynamic", "raw", "compact"].contains(a[1])) ||
    (a.length() == 6 && ["patch", "read"].contains(a[1])) else {
    fail(
      "usage: compare A B | expand IN NEW_SECTORS OUT | convert IN (fixed|dynamic) OUT | (info|check) IN | (fixed|dynamic|raw|compact) IN OUT | read IN LBA COUNT OUT | patch IN LBA FILE OUT",
    )
  }
  let size = open_file(0, path(a[2]))
  guard size >= 0 else { fail("cannot open input") }
  if compare {
    let other = open_file(1, path(a[3]))
    guard other >= 0 else { fail("cannot open second input") }
    let left = @moonvhd.open_disk(size, (p, n) => load(0, p, n))
    let right = @moonvhd.open_disk(other, (p, n) => load(1, p, n))
    match left.first_difference(right) {
      None => println("identical")
      Some(lba) => println("first difference at LBA \{lba}")
    }
    return
  }
  if inspect {
    let disk = @moonvhd.open_disk(size, (p, n) => load(0, p, n))
    if a[1] == "check" {
      disk.check()
      println("OK")
    } else {
      let d = disk.info()
      let kind = if d.format is Fixed { "fixed" } else { "dynamic" }
      let result : Json = {
        "format": Json(kind),
        "uuid": Json(d.uuid),
        "virtual_size": Json(d.virtual_size.to_double()),
        "file_size": Json(d.file_size.to_double()),
        "block_size": Json(d.block_size),
        "allocated_blocks": Json(d.allocated_blocks),
        "total_blocks": Json(d.total_blocks),
      }
      println(result.stringify())
    }
    return
  }
  let name = a[a.length() - 1]
  let dest = path(name)
  let tmp = path(name + ".moonvhd.tmp")
  guard open_file(2, tmp) == 0 else { fail("cannot create temporary file") }
  {
    errdefer ignore(finish(tmp, dest, 0))
    let expected = convert(a, size)
    guard length() == expected else { fail("length mismatch") }
    if a[1] != "raw" && a[1] != "read" {
      ignore(@moonvhd.open_disk(expected, (p, n) => load(2, p, n)))
    }
  }
  guard finish(tmp, dest, 1) == 1 else {
    fail("output exists or cannot publish file")
  }
}

///|
fn main {
  run(@env.args()) catch {
    e => {
      println(e)
      fail_exit()
    }
  }
}
