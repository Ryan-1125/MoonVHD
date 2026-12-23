///|
fn put(b : FixedArray[Byte], p : Int32, n : Int32, value : Int64) -> Unit {
  for i in 0..<n {
    b[p + n - 1 - i] = (value >> (8 * i)).to_byte()
  }
}

///|
fn seal(b : FixedArray[Byte], p : Int32) -> Bytes {
  let mut sum = 0L
  for v in b {
    sum += v.to_int().to_int64()
  }
  put(b, p, 4, -1 - sum)
  Bytes::from_array(b)
}

// Legacy CHS geometry from the Virtual Hard Disk Image Format specification.

///|
fn geometry(size : Int64) -> Int64 {
  let total = (size / 512).min(65535L * 16 * 255)
  let mut s = 17L
  let mut h = ((total / s + 1023) / 1024).max(4)
  if total >= 65535L * 16 * 63 {
    s = 255
    h = 16
  } else if h > 16 || total / s >= h * 1024 {
    s = 31
    h = 16
    if total / s >= h * 1024 {
      s = 63
    }
  }
  total / s / h * 65536 + h * 256 + s
}

///|
fn footer(size : Int64, dynamic : Bool) -> Bytes raise {
  let f : FixedArray[Byte] = FixedArray::make(512, 0)
  f.blit_from_bytes(0, b"conectix", 0, 8)
  put(f, 8, 4, 2)
  put(f, 12, 4, 65536)
  put(f, 16, 8, if dynamic { 512 } else { -1 })
  put(f, 24, 4, @env.now().reinterpret_as_int64() / 1000 - 946684800)
  f.blit_from_bytes(28, b"mVHD", 0, 4)
  put(f, 32, 4, 65536)
  f.blit_from_bytes(36, b"Wi2k", 0, 4)
  put(f, 40, 8, size)
  put(f, 48, 8, size)
  put(f, 56, 4, geometry(size))
  put(f, 60, 4, if dynamic { 3 } else { 2 })
  guard @env.rand(16) is Some(id) else {
    raise Invalid("UUID generation failed")
  }
  f.blit_from_bytes(68, id, 0, 16)
  f[74] = (id[6] & 15) | 64
  f[76] = (id[8] & 63) | 128
  seal(f, 64)
}

///|
fn sparse_header(count : Int32) -> Bytes {
  let h : FixedArray[Byte] = FixedArray::make(1024, 0)
  h.blit_from_bytes(0, b"cxsparse", 0, 8)
  put(h, 8, 8, -1)
  put(h, 16, 8, 1536)
  put(h, 24, 4, 65536)
  put(h, 28, 4, count.to_int64())
  put(h, 32, 4, 2097152)
  seal(h, 36)
}

///|
/// Stream aligned raw bytes to a fresh, empty, random-access sink.
/// Returns the physical file length. Discard the sink if any callback fails.
pub fn create_disk(
  size : Int64,
  format : Format,
  source : (Int64, Int32) -> Bytes raise,
  write : (Int64, Bytes) -> Unit raise,
) -> Int64 raise {
  encode(size, format, source, write, (_, _) => false)
}

///|
fn encode(
  size : Int64,
  format : Format,
  source : (Int64, Int32) -> Bytes raise,
  write : (Int64, Bytes) -> Unit raise,
  hole : (Int64, Int32) -> Bool,
) -> Int64 raise {
  capacity(size)
  let dynamic = format is Dynamic
  let f = footer(size, dynamic)
  let count = ((size + 2097151) / 2097152).to_int()
  let table : FixedArray[Byte] = FixedArray::make(
    (count + 127) / 128 * 512,
    255,
  )
  let mut pos = 0L
  if dynamic {
    write(0, f)
    write(512, sparse_header(count))
    pos = 1536 + table.length().to_int64()
  }
  for i in 0..<count {
    let offset = i.to_int64() * 2097152
    let len = (size - offset).min(2097152).to_int()
    if dynamic && hole(offset, len) {
      continue
    }
    let data = exact(source, offset, len)
    if dynamic {
      let bits : FixedArray[Byte] = FixedArray::make(512, 0)
      let mut allocated = false
      for j in 0..<(len / 512) {
        for k in 0..<512 {
          if data[j * 512 + k] != 0 {
            allocated = true
            bits[j / 8] = bits[j / 8] | (128 >> (j % 8)).to_byte()
            break
          }
        }
      }
      if !allocated {
        continue
      }
      guard pos / 512 < 4294967295L else {
        raise Invalid("BAT offset overflow")
      }
      put(table, i * 4, 4, pos / 512)
      write(pos, Bytes::from_array(bits))
      pos += 512
    }
    write(pos, data)
    pos += len.to_int64()
    if dynamic && len < 2097152 {
      write(pos, Bytes::make(2097152 - len, 0))
      pos += 2097152 - len.to_int64()
    }
  }
  if dynamic {
    write(1536, Bytes::from_array(table))
  }
  write(pos, f)
  pos + 512
}

///|
/// Copy a disk with a sector-aligned replacement. Keep the input immutable.
pub fn Disk::write_sectors(
  self : Disk,
  lba : Int64,
  data : Bytes,
  write : (Int64, Bytes) -> Unit raise,
) -> Int64 raise {
  let n = data.length().to_int64()
  guard n > 0 &&
    n % 512 == 0 &&
    lba >= 0 &&
    lba <= (self.size - n) / 512 &&
    n <= self.size else {
    raise Invalid("patch range")
  }
  let start = lba * 512
  create_disk(
    self.size,
    self.format,
    (offset, len) => {
      let original = self.read_sectors(offset / 512, len / 512)
      let lo = start.max(offset)
      let hi = (start + n).min(offset + len.to_int64())
      if hi <= lo {
        return original
      }
      let buf = original.to_fixedarray()
      buf.blit_from_bytes(
        (lo - offset).to_int(),
        data,
        (lo - start).to_int(),
        (hi - lo).to_int(),
      )
      Bytes::from_array(buf)
    },
    write,
  )
}
