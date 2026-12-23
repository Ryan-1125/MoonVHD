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

///|
test "write into a sparse partial final block and restore the hole" {
  let len = 2097664L
  let sparse : FixedArray[Byte] = FixedArray::make(2560, 0)
  let size = create_disk(len, Dynamic, (_, n) => Bytes::make(n, 0), (p, b) => {
    sparse.blit_from_bytes(p.to_int(), b, 0, b.length())
  })
  assert_eq(size, 2560L)
  let disk = parse(sparse)
  let updated : FixedArray[Byte] = FixedArray::make(2100224, 0)
  let sector = Bytes::make(512, 42)
  let written = disk.write_sectors(4096, sector, (p, b) => {
    updated.blit_from_bytes(p.to_int(), b, 0, b.length())
  })
  assert_eq(written, 2100224L)
  assert_eq(disk.read_sectors(4096, 1), Bytes::make(512, 0))
  let copy = parse(updated)
  assert_eq(copy.read_sectors(4096, 1), sector)
  assert_eq(copy.write_sectors(4096, Bytes::make(512, 0), (_, _) => ()), 2560L)
}

///|
test "stop immediately on partial output at every stage of dynamic creation" {
  // Initial footer, header, bitmap, data, padding, BAT, final footer.
  let offsets : Array[Int64] = [0, 512, 2048, 2560, 3072, 1536, 2099712]
  for stage in 0..<offsets.length() {
    let mut calls = 0
    let sink : FixedArray[Byte] = FixedArray::make(2100224, 0x55)
    let mut partial = 0
    let result = Some(
      create_disk(512, Dynamic, (_, n) => Bytes::make(n, 42), (p, b) => {
        let index = calls
        calls += 1
        assert_eq(p, offsets[index])
        if index == stage {
          partial = b.length() / 2
          sink.blit_from_bytes(p.to_int(), b, 0, partial)
          assert_eq(sink[p.to_int() + partial], 0x55)
          raise Invalid("injected short write")
        }
        sink.blit_from_bytes(p.to_int(), b, 0, b.length())
      }),
    ) catch {
      Invalid("injected short write") => None
      e => raise e
    }
    assert_true(result is None)
    assert_eq(calls, stage + 1)
    assert_true(partial > 0)
  }
}

///|
test "failed patch keeps the source readable and propagates the sink error" {
  let disk = parse(fixture(Fixed))
  let before = disk.read_sectors(0, 1)
  let mut calls = 0
  let result = Some(
    disk.write_sectors(0, Bytes::make(512, 77), (p, _) => {
      calls += 1
      if p == disk.size {
        raise Invalid("footer write failed")
      }
    }),
  ) catch {
    Invalid("footer write failed") => None
    e => raise e
  }
  assert_true(result is None)
  assert_eq(calls, 2)
  assert_eq(disk.read_sectors(0, 1), before)
}

///|
test "info, check and compact allocated zero blocks" {
  let input = fixture(Dynamic)
  let disk = parse(input)
  let info = disk.info()
  assert_eq(info.uuid.length(), 36)
  assert_eq(info.allocated_blocks, 1)
  assert_eq(info.total_blocks, 1)
  assert_eq(info.file_size, 2100224L)
  disk.check()
  input[2560] = 0
  input[2560 + 4096] = 0
  let out : FixedArray[Byte] = FixedArray::make(2560, 0)
  let reopened = parse(input)
  assert_eq(
    reopened.compact((p, b) => out.blit_from_bytes(p.to_int(), b, 0, b.length())),
    2560L,
  )
  let copy = parse(out)
  assert_eq(copy.info().allocated_blocks, 0)
  assert_eq(copy.read_sectors(4095, 1), Bytes::make(512, 0))
  copy.check()
}

///|
test "check and compact reject hidden data" {
  let input = fixture(Dynamic)
  input[2048] = 0
  let disk = parse(input)
  assert_true(
    (Some(disk.check()) catch {
      Invalid(_) => None
      e => raise e
    })
    is None,
  )
  assert_true(
    (Some(disk.compact((_, _) => ())) catch {
      Invalid(_) => None
      e => raise e
    })
    is None,
  )
}

///|
test "fixed check detects late short read" {
  let f = footer(4194304, false)
  let disk = open_disk(4194816, (p, n) => {
    if p == 4194304 {
      f
    } else if p == 0 {
      Bytes::make(n, 0)
    } else {
      b""
    }
  })
  assert_eq(disk.info().block_size, 0)
  assert_true(
    (Some(disk.check()) catch {
      Invalid(_) => None
      e => raise e
    })
    is None,
  )
  assert_true(
    (Some(disk.compact((_, _) => ())) catch {
      Invalid(_) => None
      e => raise e
    })
    is None,
  )
}
