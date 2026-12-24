///|
pub struct DiskInfo {
  format : Format
  virtual_size : Int64
  file_size : Int64
  uuid : String
  block_size : Int32
  allocated_blocks : Int32
  total_blocks : Int32
}

///|
/// Metadata only. Fixed images have no BAT and report zero block counters.
pub fn Disk::info(self : Disk) -> DiskInfo {
  let mut id = ""
  for i in 0..<16 {
    if i == 4 || i == 6 || i == 8 || i == 10 {
      id = id + "-"
    }
    let hex = self.uuid[i].to_hex()
    if hex.length() == 1 {
      id = id + "0"
    }
    id = id + hex
  }
  let total = if self.block == 0 {
    0
  } else {
    ((self.size - 1) / self.block.to_int64() + 1).to_int()
  }
  {
    format: self.format,
    virtual_size: self.size,
    file_size: self.length,
    uuid: id,
    block_size: self.block,
    allocated_blocks: self.allocated,
    total_blocks: total,
  }
}

///|
/// Scan all addressable data in bounded chunks, skipping unallocated blocks.
pub fn Disk::check(self : Disk) -> Unit raise {
  let mut pos = 0L
  while pos < self.size {
    let mut len = (self.size - pos).min(2097152)
    if self.block != 0 {
      let unit = self.block.to_int64()
      let index = (pos / unit).to_int()
      let remaining = (unit - pos % unit).min(self.size - pos)
      if number(self.table, index * 4, 4) == 4294967295L {
        pos += remaining
        continue
      }
      len = len.min(remaining)
    }
    ignore(self.read_sectors(pos / 512, (len / 512).to_int()))
    pos += len
  }
}

///|
/// Rebuild a dynamic disk in a separate empty sink, dropping zero blocks.
pub fn Disk::compact(
  self : Disk,
  write : (Int64, Bytes) -> Unit raise,
) -> Int64 raise {
  guard self.format is Dynamic else {
    raise Invalid("compact requires a dynamic VHD")
  }
  self.convert(Dynamic, write)
}

///|
fn Disk::hole(self : Disk, p : Int64, n : Int32) -> Bool {
  if p >= self.size {
    return true
  }
  if self.format is Fixed {
    return false
  }
  let unit = self.block.to_int64()
  let last = ((self.size.min(p + n.to_int64()) - 1) / unit).to_int()
  for i in (p / unit).to_int()..<=last {
    if number(self.table, 4 * i, 4) != 4294967295L {
      return false
    }
  }
  true
}

///|
/// Convert directly to another VHD format in a fresh output.
pub fn Disk::convert(
  self : Disk,
  target : Format,
  write : (Int64, Bytes) -> Unit raise,
) -> Int64 raise {
  encode(
    self.size,
    target,
    (p, n) => self.read_sectors(p / 512, n / 512),
    write,
    (p, n) => self.hole(p, n),
  )
}

///|
/// Grow to a sector-aligned byte size; the new address range reads as zero.
pub fn Disk::expand(
  self : Disk,
  size : Int64,
  write : (Int64, Bytes) -> Unit raise,
) -> Int64 raise {
  guard size > self.size else {
    raise Invalid("new capacity must exceed current capacity")
  }
  encode(
    size,
    self.format,
    (p, n) => {
      if p >= self.size {
        return Bytes::make(n, 0)
      }
      let used = (self.size - p).min(n.to_int64()).to_int()
      let data = self.read_sectors(p / 512, used / 512)
      if used == n {
        return data
      }
      let buf : FixedArray[Byte] = FixedArray::make(n, 0)
      buf.blit_from_bytes(0, data, 0, used)
      Bytes::from_array(buf)
    },
    write,
    (p, n) => self.hole(p, n),
  )
}

///|
/// First differing LBA, including the first sector present on only one disk.
pub fn Disk::first_difference(self : Disk, other : Disk) -> Int64? raise {
  let limit = self.size.min(other.size)
  let mut pos = 0L
  while pos < limit {
    let n = (limit - pos).min(2097152).to_int()
    if !(self.hole(pos, n) && other.hole(pos, n)) {
      let a = self.read_sectors(pos / 512, n / 512)
      let b = other.read_sectors(pos / 512, n / 512)
      if a != b {
        for i in 0..<n {
          if a[i] != b[i] {
            return Some((pos + i.to_int64()) / 512)
          }
        }
      }
    }
    pos += n.to_int64()
  }
  if self.size == other.size {
    None
  } else {
    Some(limit / 512)
  }
}
