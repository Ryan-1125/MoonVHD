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
  encode(
    self.size,
    Dynamic,
    (p, n) => self.read_sectors(p / 512, n / 512),
    write,
    (p, n) => {
      let unit = self.block.to_int64()
      let first = (p / unit).to_int()
      let last = ((p + n.to_int64() - 1) / unit).to_int()
      for i in first..<=last {
        if number(self.table, 4 * i, 4) != 4294967295L {
          return false
        }
      }
      true
    },
  )
}
