///|
pub suberror VhdError {
  Invalid(String)
}

///|
pub(all) enum Format {
  Fixed
  Dynamic
}

///|
pub struct Disk {
  size : Int64
  format : Format
  priv uuid : Bytes
  priv length : Int64
  priv allocated : Int32
  priv source : (Int64, Int32) -> Bytes raise
  priv block : Int32
  priv table : Bytes
}

///|
fn number(b : Bytes, pos : Int32, width : Int32) -> Int64 {
  let mut n = 0L
  for i in pos..<(pos + width) {
    n = n * 256 + b[i].to_int().to_int64()
  }
  n
}

///|
fn exact(
  source : (Int64, Int32) -> Bytes raise,
  offset : Int64,
  n : Int32,
) -> Bytes raise {
  let data = source(offset, n)
  guard data.length() == n else { raise Invalid("short read") }
  data
}

///|
fn capacity(size : Int64) -> Unit raise {
  guard size > 0 && size <= 2199023255040L && size % 512 == 0 else {
    raise Invalid("capacity or alignment")
  }
}

///|
fn bitmap_size(block : Int32) -> Int32 {
  (block + 2097151) / 2097152 * 512
}

///|
/// Open a classic disk using a byte-addressed random access reader.
pub fn open_disk(
  length : Int64,
  source : (Int64, Int32) -> Bytes raise,
) -> Disk raise {
  guard length >= 1024 && length % 512 == 0 else {
    raise Invalid("file length")
  }
  let end = length - 512
  let f = exact(source, end, 512)
  guard f[0:8].to_owned() == b"conectix" &&
    checksum_valid(f) &&
    number(f, 12, 4) == 65536 &&
    number(f, 8, 4) == 2 &&
    f[84] == 0 else {
    raise Invalid("footer")
  }
  let size = number(f, 48, 8)
  capacity(size)
  let uuid = f[68:84].to_owned()
  let kind = number(f, 60, 4)
  if kind == 2 {
    guard size == end && number(f, 16, 8) == -1 else {
      raise Invalid("fixed layout")
    }
    return {
      size,
      length,
      uuid,
      allocated: 0,
      format: Fixed,
      source,
      block: 0,
      table: b"",
    }
  }
  guard kind == 3 else { raise Invalid("unsupported disk type") }
  let header = number(f, 16, 8)
  guard header >= 512 &&
    header % 512 == 0 &&
    header <= end - 1024 &&
    exact(source, 0, 512) == f else {
    raise Invalid("dynamic footer or offset")
  }
  let h = exact(source, header, 1024)
  guard h[0:8].to_owned() == b"cxsparse" &&
    checksum_valid(h) &&
    number(h, 8, 8) == -1 &&
    number(h, 24, 4) == 65536 else {
    raise Invalid("sparse header")
  }
  let block = number(h, 32, 4).to_int()
  guard block >= 512 && block <= 33554432 && (block & (block - 1)) == 0 else {
    raise Invalid("block size")
  }
  let count = number(h, 28, 4)
  let unit = block.to_int64()
  let start = number(h, 16, 8)
  let bytes = (count + 127) / 128 * 512
  // Metadata and data may occur in any order. Bound each interval
  // before adding lengths, then allow touching but not overlapping ranges.
  guard count >= (size + unit - 1) / unit &&
    count <= 4194304 &&
    start >= 512 &&
    start % 512 == 0 &&
    start <= end - bytes &&
    (start + bytes <= header || start >= header + 1024) else {
    raise Invalid("BAT layout")
  }
  let table = exact(source, start, bytes.to_int())
  let offsets : Array[Int64] = []
  let span = unit + bitmap_size(block).to_int64()
  for i in 0..<count.to_int() {
    let sector = number(table, i * 4, 4)
    if sector != 4294967295L {
      let pos = sector * 512
      guard i.to_int64() * unit < size &&
        pos >= 512 &&
        pos <= end - span &&
        (pos + span <= header || pos >= header + 1024) &&
        (pos + span <= start || pos >= start + bytes) else {
        raise Invalid("BAT entry outside data")
      }
      offsets.push(pos)
    }
  }
  offsets.sort()
  for i in 1..<offsets.length() {
    guard offsets[i] - offsets[i - 1] >= span else {
      raise Invalid("overlapping blocks")
    }
  }
  {
    size,
    length,
    uuid,
    allocated: offsets.length(),
    format: Dynamic,
    source,
    block,
    table,
  }
}

///|
/// Read 1 to 4096 sectors. Reject hidden nonzero data under clear bits.
pub fn Disk::read_sectors(
  self : Disk,
  lba : Int64,
  count : Int32,
) -> Bytes raise {
  guard lba >= 0 &&
    count > 0 &&
    count <= 4096 &&
    lba <= self.size / 512 - count.to_int64() else {
    raise Invalid("sector range")
  }
  if self.format is Fixed {
    return exact(self.source, lba * 512, count * 512)
  }
  let result : FixedArray[Byte] = FixedArray::make(count * 512, 0)
  let sectors = self.block / 512
  let bitmap = bitmap_size(self.block)
  let mut done = 0
  while done < count {
    let current = lba + done.to_int64()
    let entry = (current / sectors.to_int64()).to_int()
    let first = (current % sectors.to_int64()).to_int()
    let n = (count - done).min(sectors - first)
    let addr = number(self.table, entry * 4, 4)
    if addr != 4294967295L {
      let bits = exact(self.source, addr * 512, bitmap)
      let data = exact(
        self.source,
        addr * 512 + (bitmap + first * 512).to_int64(),
        n * 512,
      )
      for i in 0..<n {
        if sector_present(bits, first + i) == Some(false) {
          for j in (i * 512)..<((i + 1) * 512) {
            guard data[j] == 0 else {
              let lba = current + i.to_int64()
              raise Invalid("nonzero absent sector at LBA \{lba}")
            }
          }
        }
      }
      result.blit_from_bytes(done * 512, data, 0, data.length())
    }
    done += n
  }
  Bytes::from_array(result)
}
