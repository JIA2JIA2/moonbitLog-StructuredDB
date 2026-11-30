///|
test "tokenize folds case and splits on non-word bytes" {
  assert_eq(@segment.tokenize(b"level=ERROR msg=ok42", 64), [
    b"level", b"error", b"msg", b"ok42",
  ])
  assert_eq(@segment.tokenize(b"hello, world! 99x", 64), [
    b"hello", b"world", b"99x",
  ])
  // A single run longer than 32 bytes is dropped entirely (33 letters).
  assert_eq(
    @segment.tokenize(b"abcdefghijklmnopqrstuvwxyzaabbccd", 64).length(),
    0,
  )
  // Underscores split words: 11 short tokens, all kept.
  assert_eq(
    @segment.tokenize(
      b"truncated_chain_long_enough_to_be_skipped_due_to_length_limit", 64,
    ).length(),
    11,
  )
  assert_eq(@segment.tokenize(b"", 64).length(), 0)
  // max_terms caps the output.
  assert_eq(@segment.tokenize(b"a b c d e", 3).length(), 3)
}

///|
test "build and lookups match record content" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  ignore(
    seg.append(b"orders", b"level=error trace_id=t9 msg=db_down", (1 : Int64)) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(b"payments", b"level=warn trace_id=t8 msg=slow", (2 : Int64)) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(b"orders", b"level=error msg=retry", (3 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  // Term postings: "error" appears in records 0 and 2, "warn" in record 1.
  assert_eq(seg.inv_term_postings(b"error"), [0, 2])
  assert_eq(seg.inv_term_postings(b"warn"), [1])
  assert_eq(seg.inv_term_postings(b"missing").length(), 0)
  // Field columns: exact name=value pairs and the record key.
  assert_eq(seg.inv_field_postings(b"level", b"error"), [0, 2])
  assert_eq(seg.inv_field_postings(b"level", b"warn"), [1])
  assert_eq(seg.inv_field_postings(b"__key__", b"payments"), [1])
  assert_eq(seg.inv_field_postings(b"level", b"fatal").length(), 0)
  // Offsets derived from postings point at the right records.
  let p0 = seg.inv_field_postings(b"trace_id", b"t9")
  assert_eq(p0.length(), 1)
  let rec = seg.get(seg.base_offset + p0[0].to_uint64()) catch { _ => panic() }
  match rec {
    Some(r) => assert_eq(r.value, b"level=error trace_id=t9 msg=db_down")
    None => panic()
  }
}

///|
test "prefix postings cover token variants (4.1 third round)" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  // Record 0 holds `payment` inside a longer token (`payment-declined`
  // splits into payment/declined); record 1 holds the plural form
  // (`payments`); record 2 has neither.
  ignore(
    seg.append(b"log", b"msg=payment-declined now", (1 : Int64)) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(b"log", b"msg=payments queue", (2 : Int64)) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(b"log", b"msg=unrelated words", (3 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  // Exact postings only see record 0 (`payment` as a full token); the
  // plural form lives in a different token.
  assert_eq(seg.inv_term_postings(b"payment"), [0])
  // Prefix postings union every token that extends the query — the
  // inverted path now agrees with the linear substring search.
  assert_eq(seg.inv_term_prefix_postings(b"payment"), [0, 1])
  assert_eq(seg.inv_term_prefix_postings(b"pay"), [0, 1])
  // Exact equality is included (the query token itself matches).
  assert_eq(seg.inv_term_prefix_postings(b"payments"), [1])
  // No token extends `declineds` — empty result.
  assert_eq(seg.inv_term_prefix_postings(b"declineds").length(), 0)
}

///|
test "inv sidecar roundtrip preserves both tables" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (5 : UInt64),
  )
  ignore(
    seg.append(b"svc", b"level=error msg=boom", (1 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  let ix = match seg.inv_index {
    Some(ix) => ix
    None => panic()
  }
  let raw = ix.encode()
  let stage = try {
    ignore(@segment.decode_inv_index(raw))
    "decode-ok"
  } catch {
    @core.MetaError::BadMagic => "bad-magic"
    @core.MetaError::BadVersion(_) => "bad-version"
    @core.MetaError::Truncated(p) => "truncated-" + p.to_string()
    @core.MetaError::BadCrc(e, a) =>
      "bad-crc-" + e.to_string() + "-" + a.to_string()
  }
  println("stage=" + stage + " total=" + raw.length().to_string())
  assert_true(stage == "decode-ok")
  let decoded = @segment.decode_inv_index(raw) catch { _ => panic() }
  assert_eq(decoded.terms.get(b"boom"), ix.terms.get(b"boom"))
  assert_eq(decoded.fields.get(b"level=error"), ix.fields.get(b"level=error"))
  assert_eq(decoded.fields.get(b"__key__=svc"), ix.fields.get(b"__key__=svc"))
  // Corrupted sidecar is rejected by the CRC.
  let raw = ix.encode()
  let bad = @core.slice(raw, 0, raw.length() - 5) + b"\x00\x00\x00\x00\x00"
  let raised = try {
    ignore(@segment.decode_inv_index(bad))
    false
  } catch {
    _ => true
  }
  assert_true(raised)
}

///|
test "inv sidecar uses columnar varint postings (3.3)" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  // 500 records sharing one field → dense columns with 500 postings each.
  for i = 0; i < 500; i = i + 1 {
    ignore(
      seg.append(b"svc", b"level=info", i.to_int64()) catch {
        _ => panic()
      },
    )
  }
  seg.build_inv_index()
  let ix = match seg.inv_index {
    Some(ix) => ix
    None => panic()
  }
  let raw = ix.encode()
  // A fixed 4-byte-per-posting layout (v1) would need ~30k bytes for these
  // tables; the varint deltas (all 1) shrink it to ~7.6k. Assert well under
  // half of the fixed-layout estimate so the compression is actually proven.
  assert_true(raw.length() < 15000)
  // Semantics unchanged after decode.
  let decoded = @segment.decode_inv_index(raw) catch { _ => panic() }
  assert_eq(decoded.fields.get(b"level=info"), ix.fields.get(b"level=info"))
  assert_eq(decoded.terms.get(b"level"), ix.terms.get(b"level"))
  assert_eq(decoded.terms.get(b"info"), ix.terms.get(b"info"))
}

///|
test "inv sidecar front coding roundtrips shared-prefix keys" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  let ids : Array[Bytes] = [b"t1", b"t2", b"t10", b"t11"]
  for id in ids {
    ignore(
      seg.append(b"svc", b"trace_id=" + id + b" msg=ok", (1 : Int64)) catch {
        _ => panic()
      },
    )
  }
  seg.build_inv_index()
  let ix = match seg.inv_index {
    Some(ix) => ix
    None => panic()
  }
  let raw = ix.encode()
  let decoded = @segment.decode_inv_index(raw) catch { _ => panic() }
  for id in ids {
    let field = b"trace_id=" + id
    assert_eq(decoded.fields.get(field), ix.fields.get(field))
    assert_eq(decoded.terms.get(id), ix.terms.get(id))
  }
  assert_eq(decoded.terms.get(b"msg"), ix.terms.get(b"msg"))
  assert_eq(decoded.terms.get(b"trace"), ix.terms.get(b"trace"))
  assert_eq(decoded.fields.get(b"__key__=svc"), ix.fields.get(b"__key__=svc"))
  assert_true(raw.length() > 0)
}

///|
test "tokenize emits UTF-8 character unigrams for CJK" {
  let t = @segment.tokenize(b"数据库连接", 16)
  assert_eq(t.length(), 5)
  assert_eq(t[0], b"数")
  assert_eq(t[1], b"据")
  assert_eq(t[2], b"库")
  assert_eq(t[3], b"连")
  assert_eq(t[4], b"接")
  // ASCII words are still tokenized as words alongside CJK characters.
  assert_eq(@segment.tokenize(b"数据库 error 42", 16), [
    b"数", b"据", b"库", b"error", b"42",
  ])
  // ASCII whitespace never produces a token.
  assert_eq(@segment.tokenize(b"  ", 16).length(), 0)
}

///|
test "inverted token intersection narrows CJK and phrase candidates (4.1)" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  ignore(
    seg.append(b"log", b"message=数据库连接失败", (1 : Int64)) catch {
      _ => panic()
    },
  )
  ignore(seg.append(b"log", b"数 据", (2 : Int64)) catch { _ => panic() })
  ignore(
    seg.append(b"log", b"user login completed", (3 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  let zh = @segment.tokenize(b"数据库", 16)
  assert_eq(seg.inv_tokens_intersection_postings(zh), [0])
  // 数/据 both occur in record 1 but are not adjacent; intersection returns it
  // as a superset and the CLI's substring refinement rejects it.
  assert_eq(
    seg.inv_tokens_intersection_postings(@segment.tokenize(b"数据", 16)),
    [0, 1],
  )
  assert_eq(
    seg.inv_tokens_intersection_postings(@segment.tokenize(b"user login", 16)),
    [2],
  )
  assert_eq(
    seg
    .inv_tokens_intersection_postings(@segment.tokenize(b"不存在", 16))
    .length(),
    0,
  )
}

///|
test "field-column intersections execute combined filters in the segment (4.2)" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  ignore(
    seg.append(
      b"orders",
      b"level=error service=orders host=h1 trace_id=t1",
      (1 : Int64),
    ) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(
      b"orders",
      b"level=info service=orders host=h1 trace_id=t2",
      (2 : Int64),
    ) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(
      b"cart",
      b"level=error service=cart host=h2 trace_id=t1",
      (3 : Int64),
    ) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(b"pay", b"level=warn host=h9", (4 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  let combo : Array[(Array[Bytes], Array[Bytes], Bool)] = [
    ([b"level"], [b"error"], false),
    ([b"service"], [b"orders"], false),
    ([b"host"], [b"h1"], false),
    ([b"trace_id"], [b"t1"], false),
  ]
  assert_eq(seg.inv_fields_intersection_postings(combo), [0])
  // A level range is a union of its rank values; combining it with service
  // still excludes the cart record.
  let range : Array[(Array[Bytes], Array[Bytes], Bool)] = [
    ([b"level"], [b"error", b"info"], false),
    ([b"service"], [b"orders"], false),
  ]
  assert_eq(seg.inv_fields_intersection_postings(range), [0, 1])
  // Non-schema service falls back to the __key__ column.
  let key_service : Array[(Array[Bytes], Array[Bytes], Bool)] = [
    ([b"service"], [b"pay"], true),
  ]
  assert_eq(seg.inv_fields_intersection_postings(key_service), [3])
  let no_match : Array[(Array[Bytes], Array[Bytes], Bool)] = [
    ([b"level"], [b"error"], false),
    ([b"trace_id"], [b"missing"], false),
  ]
  assert_eq(seg.inv_fields_intersection_postings(no_match).length(), 0)
}

///|
test "field columns normalize aliases, JSON and value case (3.2)" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  // OTel JSON record: `parse_kv_pairs` sees no pairs, so before the JSON
  // flattening the field columns stayed empty and `--indexed` pushdown
  // skipped the whole segment (false negatives).
  ignore(
    seg.append(
      b"log",
      b"{\"severity_text\":\"ERROR\",\"service\":{\"name\":\"orders\"},\"message\":\"boom\"}",
      (1 : Int64),
    ) catch {
      _ => panic()
    },
  )
  // Alias-shaped KV record: names squash to the 2.2 canonical slots.
  ignore(
    seg.append(b"svc", b"severity=Warn service_name=orders", (2 : Int64)) catch {
      _ => panic()
    },
  )
  // Non-canonical fields keep their literal name/value.
  ignore(
    seg.append(b"log", b"order_id=AB-42 status=OK", (3 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  // JSON values land in the columns as canonical name + lowercase value.
  assert_eq(seg.inv_field_postings(b"level", b"error"), [0])
  assert_eq(seg.inv_field_postings(b"service", b"orders"), [0, 1])
  assert_eq(seg.inv_field_postings(b"message", b"boom"), [0])
  // Alias names and mixed-case values fold into the same columns.
  assert_eq(seg.inv_field_postings(b"level", b"warn"), [1])
  // Probing the original casing misses (values are stored folded)…
  assert_eq(seg.inv_field_postings(b"level", b"ERROR").length(), 0)
  // …and non-canonical fields stay literal.
  assert_eq(seg.inv_field_postings(b"order_id", b"AB-42"), [2])
  assert_eq(seg.inv_field_postings(b"status", b"OK"), [2])
  // Keys keep their original case in the `__key__` column.
  assert_eq(seg.inv_field_postings(b"__key__", b"svc"), [1])
}

///|
test "field columns carry container-wrapped JSON records" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  ignore(
    seg.append(
      b"log",
      b"2026-11-25T10:00:00.123456789Z stdout F {\"level\":\"error\",\"service\":\"checkout\",\"message\":\"db timeout\"}",
      (1 : Int64),
    ) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  // The pre-filter used to flatten only a leading `{` and saw empty columns
  // here, so `query --indexed` skipped the whole segment even though the
  // filter side (ctx_value_fields) held the match — 0 results against a
  // 1-hit linear query.
  assert_eq(seg.inv_field_postings(b"service", b"checkout").length(), 1)
  assert_eq(seg.inv_field_postings(b"level", b"error").length(), 1)
  // Trailing --meta kv pairs land in the columns too.
  ignore(
    seg.append(
      b"log",
      b"{\"level\":\"warn\",\"service\":\"orders\"} env=prod region=cn-north",
      (2 : Int64),
    ) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  assert_eq(seg.inv_field_postings(b"env", b"prod").length(), 1)
}

///|
test "sidecar halves decode independently (3.2)" {
  let store = @backend_mem.MemLog::new()
  let seg : @segment.Segment[@backend_mem.MemLog, @backend_mem.MemLog] = @segment.Segment::new(
    store,
    store,
    (0 : UInt64),
  )
  ignore(
    seg.append(b"orders", b"level=error msg=db_down", (1 : Int64)) catch {
      _ => panic()
    },
  )
  ignore(
    seg.append(b"payments", b"level=warn msg=slow", (2 : Int64)) catch {
      _ => panic()
    },
  )
  seg.build_inv_index()
  let data = match seg.inv_index {
    Some(ix) => ix.encode()
    None => panic()
  }
  // Query --indexed reads fields without materializing the term table.
  let fields_only = @segment.decode_inv_fields(data) catch { _ => panic() }
  assert_eq(fields_only.terms.length(), 0)
  match fields_only.fields.get(b"level=error") {
    Some(arr) => assert_eq(arr, [0])
    None => panic()
  }
  // search --inverted reads terms without the field columns.
  let terms_only = @segment.decode_inv_terms(data) catch { _ => panic() }
  assert_eq(terms_only.fields.length(), 0)
  match terms_only.terms.get(b"error") {
    Some(arr) => assert_eq(arr, [0])
    None => panic()
  }
  // The full decoder remains the union of both halves.
  let full = @segment.decode_inv_index(data) catch { _ => panic() }
  assert_true(full.terms.length() > 0)
  assert_true(full.fields.length() > 0)
}
