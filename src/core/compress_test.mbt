///|
test "rle round-trips assorted data" {
  let cases : Array[Bytes] = [
    b"", b"a", b"abc", b"aabbcc", b"\xff", b"\xff\xff\xff", b"\xff\x00\xff\xff\x00\x00\x00\x00",
    b"key\x00\x00\x00\x00value",
  ]
  for c in cases {
    let enc = @core.rle_compress(c)
    let dec = @core.rle_decompress(enc, c.length().to_int64()) catch {
      _ => panic()
    }
    assert_eq(dec, c)
  }
}

///|
test "rle compacts long runs" {
  let data = @buffer.Buffer::Buffer()
  for i = 0; i < 1000; i = i + 1 {
    data.write_byte((7 : Byte))
  }
  let src = data.to_bytes()
  let enc = @core.rle_compress(src)
  assert_true(enc.length() < src.length())
  let dec = @core.rle_decompress(enc, src.length().to_int64()) catch {
    _ => panic()
  }
  assert_eq(dec, src)
}

///|
test "rle decompress rejects a truncated escape" {
  let mut raised = false
  try {
    let _ = @core.rle_decompress(b"\xff\x05", (10 : Int64))
  } catch {
    _ => raised = true
  }
  assert_true(raised)
}

///|
test "lzss round-trips assorted data" {
  let cases : Array[Bytes] = [
    b"", b"a", b"abc", b"aaaaaaaaaaaaaaaaaaaaaaaa", b"abcabcabcabcabcabc", b"the quick brown fox jumps over the lazy dog",
    b"aaaaaaaaaabbbbbbbbbbccccccccccaaaaaaaaaa",
  ]
  for c in cases {
    let enc = @core.lz_compress(c)
    let dec = @core.lz_decompress(enc, c.length().to_int64()) catch {
      _ => panic()
    }
    assert_eq(dec, c)
  }
}

///|
test "lzss compacts repeated data" {
  let buf = @buffer.Buffer::Buffer()
  for i = 0; i < 200; i = i + 1 {
    buf.write_bytesview(b"abcdefgh")
  }
  let src = buf.to_bytes()
  let enc = @core.lz_compress(src)
  assert_true(enc.length() < src.length())
  let dec = @core.lz_decompress(enc, src.length().to_int64()) catch {
    _ => panic()
  }
  assert_eq(dec, src)
}

///|
test "lzss round-trips a patterned buffer" {
  let buf = @buffer.Buffer::Buffer()
  for i = 0; i < 5000; i = i + 1 {
    buf.write_byte((i % 7).to_byte())
  }
  let src = buf.to_bytes()
  let enc = @core.lz_compress(src)
  let dec = @core.lz_decompress(enc, src.length().to_int64()) catch {
    _ => panic()
  }
  assert_eq(dec, src)
}

///|
test "lzss finds repeated log lines beyond the old 64-byte scan" {
  let line = b"level=info service=orders host=h1 trace_id=t123456 message=user login completed ok\n"
  let buf = @buffer.Buffer::Buffer()
  for i = 0; i < 200; i = i + 1 {
    buf.write_bytesview(line)
  }
  let src = buf.to_bytes()
  let enc = @core.lz_compress(src)
  // Repeats are ~89 bytes apart (> the old 64-candidate linear scan), so the
  // previous matcher missed them and the "compressed" output grew.
  assert_true(enc.length() < src.length() / 2)
  let dec = @core.lz_decompress(enc, src.length().to_int64()) catch {
    _ => panic()
  }
  assert_eq(dec, src)
}

///|
test "rle decompress clamps a run that overflows raw_len (3.3)" {
  // A run of 5 'x' encoded by rle_compress; with raw_len=2 a truncated
  // stream must not write past the allocation — the run is clamped to the
  // bound instead of growing the output beyond it.
  let src = b"xxxxx"
  let enc = @core.rle_compress(src)
  let dec = @core.rle_decompress(enc, (2 : Int64)) catch { _ => panic() }
  assert_eq(dec, b"xx")
}

///|
fn columnar_fixture() -> Bytes {
  let buf = @buffer.Buffer::Buffer()
  let recs : Array[@core.Record] = [
    {
      offset: (0 : UInt64),
      timestamp: (1700000000000 : Int64),
      kind: @core.RecordKind::Put,
      key: b"orders",
      value: b"level=info service=orders host=h1 message=user login completed ok",
    },
    {
      offset: (1 : UInt64),
      timestamp: (1700000000001 : Int64),
      kind: @core.RecordKind::Put,
      key: b"orders",
      value: b"level=error service=orders host=h1 message=payment failed trace=t1",
    },
    {
      offset: (2 : UInt64),
      timestamp: (1700000000100 : Int64),
      kind: @core.RecordKind::Delete,
      key: b"cart",
      value: b"",
    },
    {
      offset: (3 : UInt64),
      timestamp: (1699999999000 : Int64),
      kind: @core.RecordKind::Put,
      key: b"支付",
      value: b"level=warn message=订单超时",
    },
    {
      offset: (4 : UInt64),
      timestamp: (1700000000002 : Int64),
      kind: @core.RecordKind::Put,
      key: b"orders",
      value: b"level=info service=orders host=h1 message=user logout completed ok",
    },
  ]
  for r in recs {
    buf.write_bytesview(r.encode())
  }
  buf.to_bytes()
}

///|
test "columnar compress/decompress round-trips every record shape (3.3)" {
  let raw = columnar_fixture()
  let enc = match @core.columnar_compress(raw) {
    Some(c) => c
    None => panic()
  }
  let dec = @core.columnar_decompress(enc, raw.length().to_int64()) catch {
    _ => panic()
  }
  assert_eq(dec, raw)
}

///|
test "columnar beats row LZSS on repeated log rows (3.3)" {
  let buf = @buffer.Buffer::Buffer()
  let svcs = [b"orders", b"cart", b"search"]
  let mut i = 0
  while i < 400 {
    let rec : @core.Record = {
      offset: i.to_uint64(),
      timestamp: (1700000000000 : Int64) + i.to_int64(),
      kind: @core.RecordKind::Put,
      key: svcs[i % 3],
      value: b"level=info service=orders host=h1 message=user login completed ok " +
      @utf8.encode(i.to_string()),
    }
    buf.write_bytesview(rec.encode())
    i = i + 1
  }
  let raw = buf.to_bytes()
  let col = match @core.columnar_compress(raw) {
    Some(c) => c
    None => panic()
  }
  let row = @core.lz_compress(raw)
  // The column frame drops the per-row 33-byte header and dictionary-encodes
  // the repeated keys, so it must be smaller than both the raw stream and the
  // row-oriented LZSS on a realistic multi-record segment.
  assert_true(col.length() < raw.length())
  assert_true(col.length() < row.length())
  let dec = @core.columnar_decompress(col, raw.length().to_int64()) catch {
    _ => panic()
  }
  assert_eq(dec, raw)
}

///|
test "columnar decompress rejects a corrupt frame (3.3)" {
  let raw = columnar_fixture()
  let enc = match @core.columnar_compress(raw) {
    Some(c) => c
    None => panic()
  }
  let mut raised = false
  try {
    let bad = @core.slice(enc, 0, 8)
    let _ = @core.columnar_decompress(bad, raw.length().to_int64())
  } catch {
    _ => raised = true
  }
  assert_true(raised)
  let mut raised2 = false
  try {
    let _ = @core.columnar_decompress(enc, (raw.length() - 1).to_int64())
  } catch {
    _ => raised2 = true
  }
  assert_true(raised2)
}
