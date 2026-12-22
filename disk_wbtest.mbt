///|
fn fixture(format : Format) -> FixedArray[Byte] raise {
  let output : FixedArray[Byte] = FixedArray::make(2100224, 0)
  let length = create_disk(
    2097152,
    format,
    (_, n) => Bytes::makei(n, i => if i == 0 || i == 4096 { 5 } else { 0 }),
    (p, b) => output.blit_from_bytes(p.to_int(), b, 0, b.length()),
  )
  FixedArray::makei(length.to_int(), i => output[i])
}

///|
fn parse(buf : FixedArray[Byte]) -> Disk raise {
  open_disk(buf.length().to_int64(), (p, n) => {
    Bytes::makei(n, i => buf[p.to_int() + i])
  })
}

///|
test "fixed layout and bounds" {
  let disk = parse(fixture(Fixed))
  assert_eq(disk.size, 2097152L)
  assert_eq(disk.read_sectors(8, 1)[0], 5)
  assert_true((Some(disk.read_sectors(4095, 2)) catch { _ => None }) is None)
  assert_true((Some(disk.read_sectors(-1, 1)) catch { _ => None }) is None)
  assert_true((Some(disk.read_sectors(0, 0)) catch { _ => None }) is None)
}

///|
test "dynamic bitmap and clear-bit consistency" {
  let buf = fixture(Dynamic)
  assert_eq(buf[2048], 128)
  assert_eq(buf[2049], 128)
  let disk = parse(buf)
  assert_eq(disk.read_sectors(1, 7), Bytes::make(3584, 0))
  buf[2048] = 0
  assert_true((Some(disk.read_sectors(0, 1)) catch { _ => None }) is None)
}

///|
test "reject invalid metadata" {
  let buf = fixture(Dynamic)
  for i in [0, 520, 1536, buf.length() - 1] {
    let old = buf[i]
    buf[i] = old ^ 1
    assert_true((Some(parse(buf)) catch { _ => None }) is None)
    buf[i] = old
  }
}

///|
test "sparse output and write failures" {
  let raw : (Int64, Int32) -> Bytes raise = (_, n) => Bytes::make(n, 0)
  let size = create_disk(4194304, Dynamic, raw, (_, _) => ())
  assert_eq(size, 2560L)
  assert_true(
    (Some(create_disk(513, Fixed, raw, (_, _) => ())) catch { _ => None })
    is None,
  )
  assert_true(
    (Some(create_disk(512, Fixed, (_, _) => b"", (_, _) => ())) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(create_disk(512, Fixed, raw, (_, _) => fail("sink"))) catch {
      _ => None
    })
    is None,
  )
}

///|
test "64-bit byte offset with virtual fixed source" {
  let size = 5368709120L
  let f = footer(size, false)
  let disk = open_disk(size + 512, (p, n) => {
    if p == size {
      f
    } else {
      Bytes::make(n, (p >> 32).to_byte())
    }
  })
  assert_eq(disk.read_sectors(8388608, 1)[0], 1)
}
