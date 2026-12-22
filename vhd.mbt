///|
/// Validate a standalone 512-byte footer or 1024-byte sparse header checksum.
pub fn checksum_valid(record : Bytes) -> Bool {
  let field = match record.length() {
    512 => 64
    1024 => 36
    _ => return false
  }
  let mut sum = 0
  for i in 0..<record.length() {
    if i < field || i >= field + 4 {
      sum += record[i].to_int()
    }
  }
  for j in 0..<4 {
    if record[field + j].to_int() != (((-1 - sum) >> (24 - 8 * j)) & 255) {
      return false
    }
  }
  true
}

///|
/// Sector index is relative to the start of a single block.
pub fn sector_present(bitmap : Bytes, index : Int32) -> Bool? {
  if index < 0 || index / 8 >= bitmap.length() {
    return None
  }
  Some((bitmap[index / 8].to_int() & (128 >> (index % 8))) != 0)
}

///|
test "bitmap byte boundary" {
  let bits = b"\x81\x40"
  for i in 0..<16 {
    assert_true(sector_present(bits, i) == Some(i == 0 || i == 7 || i == 9))
  }
  assert_true(sector_present(bits, -1) == None)
  assert_true(sector_present(bits, 16) == None)
}

///|
test "big endian ones complement excludes checksum field" {
  for pair in [(512, 64), (1024, 36)] {
    let (size, pos) = pair
    let buf : FixedArray[Byte] = FixedArray::make(size, 0)
    buf[0] = 255
    buf[1] = 2
    buf[pos] = 255
    buf[pos + 1] = 255
    buf[pos + 2] = 254
    buf[pos + 3] = 254
    assert_true(checksum_valid(Bytes::from_array(buf)))
    buf[size - 1] = 1
    assert_false(checksum_valid(Bytes::from_array(buf)))
  }
  assert_false(checksum_valid(b""))
}
