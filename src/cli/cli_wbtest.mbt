// Internal tests for the 6.4 third-pass selfmon window primitives:
// the `{"ts":` fast extraction and the backward window-boundary locator.
// Both only skip rows; a foreign or hand-edited row must degrade to the
// conservative full scan, never to a wrong count.

///|
test "selfmon_line_ts extracts machine rows and rejects foreign ones (6.4)" {
  // Machine rows (audit_log / selfmon_report_error layout): no spaces.
  assert_eq(
    selfmon_line_ts(b"{\"ts\":1794429443160,\"actor\":\"local\"}"),
    1794429443160L,
  )
  assert_eq(selfmon_line_ts(b"{\"ts\":7,\"cmd\":\"query\"}"), 7L)
  // A hand-edited row with a space after the colon is not machine format.
  assert_eq(selfmon_line_ts(b"{\"ts\": 1794429443160,\"a\":1}"), -1L)
  // Not a ts-led object at all.
  assert_eq(selfmon_line_ts(b"{\"cmd\":\"query\",\"ts\":5}"), -1L)
  assert_eq(selfmon_line_ts(b"garbage"), -1L)
  // Short rows and a prefix without digits.
  assert_eq(selfmon_line_ts(b"{\"ts\":"), -1L)
  assert_eq(selfmon_line_ts(b"{\"ts\":x}"), -1L)
  assert_eq(selfmon_line_ts(b""), -1L)
}

///|
test "selfmon_window_boundary locates the in-window tail (6.4)" {
  // Append-order rows (old -> new) like the real AUDIT trail.
  let row = fn(ts : Int64) -> Bytes {
    @utf8.encode(
      "{\"ts\":" +
      ts.to_string() +
      ",\"actor\":\"local\",\"action\":\"query\",\"decision\":\"allow\",\"target\":\"x\",\"prev\":\"00000000\"}",
    )
  }
  // 10 old rows then 3 in-window rows: boundary is the first in-window row.
  let mut data : Bytes = b""
  for i in 0..<10 {
    data = data + row(1000L + i.to_int64()) + b"\n"
  }
  for i in 0..<3 {
    data = data + row(5000L + i.to_int64()) + b"\n"
  }
  let rowlen = row(1000L).length() + 1
  assert_eq(selfmon_window_boundary(data, 5000L), 10 * rowlen)
  // Whole file in window: the first row alone decides — boundary 0.
  assert_eq(selfmon_window_boundary(data, 0L), 0)
  assert_eq(selfmon_window_boundary(data, 1000L), 0)
  // Nothing in window: boundary points at the last (oldest) row; the
  // forward parse then filters it out by ts.
  assert_eq(selfmon_window_boundary(data, 999999L), 13 * rowlen)
  // Empty and newline-only inputs scan nothing.
  assert_eq(selfmon_window_boundary(b"", 0L), 0)
  assert_eq(selfmon_window_boundary(b"\n\n\n", 0L), 0)
  // A foreign row at the tail (no {"ts": prefix) degrades to a full scan.
  let foreign = data + b"not-json-at-all\n"
  assert_eq(selfmon_window_boundary(foreign, 5000L), 0)
  // A hand-edited first row (space after the colon) also degrades.
  let mut spaced : Bytes = b""
  for i in 0..<5 {
    spaced = spaced +
      @utf8.encode(
        "{\"ts\": " + (1000L + i.to_int64()).to_string() + ",\"a\":1}\n",
      )
  }
  assert_eq(selfmon_window_boundary(spaced, 1001L), 0)
}

///|
test "drill audit and batches reconciliation (6.5)" {
  let bak = "/tmp/moonlog-wbtest-drill-bak"
  let rst = "/tmp/moonlog-wbtest-drill-rst"
  remove_tree(bak)
  remove_tree(rst)
  ignore(@backend_native.ensure_dir(bak))
  ignore(@backend_native.ensure_dir(rst))
  // No audit trail and no batch ledger on either side: absent.
  assert_eq(drill_audit_check(bak, rst), "absent")
  assert_eq(drill_batches_check(bak, rst), "absent")
  assert_eq(drill_audit_stats(bak), (0, 0L))
  // Identical audit set (live AUDIT + one rotation) on both sides: ok.
  let row1 = b"{\"ts\":1,\"actor\":\"local\",\"action\":\"query\"}\n"
  let row2 = b"{\"ts\":0,\"actor\":\"local\",\"action\":\"stats\"}\n"
  @backend_native.write_file(bak + "/AUDIT", row1) catch {
    _ => ()
  }
  @backend_native.write_file(bak + "/AUDIT.1", row2) catch {
    _ => ()
  }
  @backend_native.write_file(rst + "/AUDIT", row1) catch {
    _ => ()
  }
  @backend_native.write_file(rst + "/AUDIT.1", row2) catch {
    _ => ()
  }
  assert_eq(drill_audit_check(bak, rst), "ok")
  assert_eq(
    drill_audit_stats(bak),
    (2, (row1.length() + row2.length()).to_int64()),
  )
  // A rotation only the backup carries: mismatch (the history was lossy).
  @backend_native.write_file(bak + "/AUDIT.2", b"{\"ts\":2}\n") catch {
    _ => ()
  }
  assert_eq(drill_audit_check(bak, rst), "mismatch")
  // A rewritten live trail: mismatch (byte-for-byte reconciliation).
  @backend_native.write_file(rst + "/AUDIT", b"{\"ts\":9}\n") catch {
    _ => ()
  }
  assert_eq(drill_audit_check(bak, rst), "mismatch")
  // Batch ledger: identical on both sides is ok, one-sided is a mismatch.
  @backend_native.write_file(bak + "/BATCHES", b"batch-77\n") catch {
    _ => ()
  }
  @backend_native.write_file(rst + "/BATCHES", b"batch-77\n") catch {
    _ => ()
  }
  assert_eq(drill_batches_check(bak, rst), "ok")
  ignore(@backend_native.remove_file(rst + "/BATCHES"))
  assert_eq(drill_batches_check(bak, rst), "mismatch")
  remove_tree(bak)
  remove_tree(rst)
}

///|
test "drill audit chain walk flags a rewritten trail (6.5)" {
  let dir = "/tmp/moonlog-wbtest-drill-chain"
  remove_tree(dir)
  // audit_log appends a linked trail: row N's prev is the CRC32 of row N-1.
  audit_log(dir, "local", "query", "allow", "t1")
  audit_log(dir, "local", "stats", "allow", "t2")
  audit_log(dir, "local", "backup", "allow", "t3")
  assert_eq(drill_audit_names(dir).length(), 1)
  assert_true(drill_audit_chain_ok(dir))
  // Rewriting the middle row keeps that row's own prev link valid but
  // breaks the link of the row after it — exactly the tampering shape the
  // chain exists to catch (row-level JSON checks stay green).
  let data = @backend_native.read_file(dir + "/AUDIT")
  let (rows, _) = split_complete_lines(data, true)
  assert_eq(rows.length(), 3)
  let mut tampered : Bytes = b""
  for i in 0..<rows.length() {
    tampered = tampered + rows[i] + (if i == 1 { b" " } else { b"" }) + b"\n"
  }
  @backend_native.write_file(dir + "/AUDIT", tampered) catch {
    _ => ()
  }
  assert_false(drill_audit_chain_ok(dir))
  remove_tree(dir)
}

///|
test "restore gates on manifest-declared segments (6.5)" {
  let src = "/tmp/moonlog-wbtest-restore-gate-src"
  let bak = "/tmp/moonlog-wbtest-restore-gate-bak"
  let rst = "/tmp/moonlog-wbtest-restore-gate-rst"
  remove_tree(src)
  remove_tree(bak)
  remove_tree(rst)
  // Build a real multi-segment directory (small roll size forces rolls).
  ignore(@backend_native.ensure_dir(src))
  let log = @backend_native.open_log_dir(src, 200)
  for i in 0..<8 {
    ignore(
      log.append(
        @utf8.encode("key" + i.to_string()),
        @utf8.encode("payload-0123456789-0123456789-" + i.to_string()),
        1000L + i.to_int64(),
      ),
    )
  }
  log.flush()
  @backend_native.flush_meta(src, log)
  close_log(log)
  let copied = @backend_native.backup_log_dir(src, bak)
  assert_true(copied >= 2)
  // A complete backup restores fine and keeps the segment count.
  assert_eq(@backend_native.restore_log_dir(bak, rst), copied)
  remove_tree(rst)
  let segs : Array[String] = []
  for name in @backend_native.list_dir(bak) {
    if name.has_suffix(".log") {
      segs.push(name)
    }
  }
  let victim = bak + "/" + segs[segs.length() - 1]
  let original = @backend_native.read_file(victim)
  // A truncated segment (crash between the manifest copy and the segment
  // copy) is rejected on size instead of restoring silently short.
  @backend_native.write_file(
    victim,
    @core.slice(original, 0, original.length() - 3),
  ) catch {
    _ => ()
  }
  let mut raised = false
  ignore(@backend_native.restore_log_dir(bak, rst)) catch {
    _ => raised = true
  }
  assert_true(raised)
  @backend_native.write_file(victim, original) catch {
    _ => ()
  }
  // A missing segment is rejected too.
  ignore(@backend_native.remove_file(victim))
  raised = false
  ignore(@backend_native.restore_log_dir(bak, rst)) catch {
    _ => raised = true
  }
  assert_true(raised)
  @backend_native.write_file(victim, original) catch {
    _ => ()
  }
  // The gate is not over-strict: the intact backup still restores.
  assert_eq(@backend_native.restore_log_dir(bak, rst), copied)
  remove_tree(src)
  remove_tree(bak)
  remove_tree(rst)
}

///|
test "restore rejects a segment the manifest does not list (6.5)" {
  let src = "/tmp/moonlog-wbtest-restore-orphan-src"
  let bak = "/tmp/moonlog-wbtest-restore-orphan-bak"
  let rst = "/tmp/moonlog-wbtest-restore-orphan-rst"
  remove_tree(src)
  remove_tree(bak)
  remove_tree(rst)
  ignore(@backend_native.ensure_dir(src))
  let log = @backend_native.open_log_dir(src, 200)
  for i in 0..<8 {
    ignore(
      log.append(
        @utf8.encode("key" + i.to_string()),
        @utf8.encode("payload-0123456789-0123456789-" + i.to_string()),
        1000L + i.to_int64(),
      ),
    )
  }
  log.flush()
  @backend_native.flush_meta(src, log)
  close_log(log)
  ignore(@backend_native.backup_log_dir(src, bak))
  // Interrupted incremental: the new segment was copied but the manifest
  // (written last, atomically) never replaced it. The manifest-declared
  // gate above cannot see this direction — the manifest is perfectly happy
  // with what it lists — yet restoring would materialize orphaned data no
  // verifier ever walks (open_log, verify, fsck and the drill all follow
  // the manifest). Rejected before any copy into the target.
  @backend_native.write_file(bak + "/9999999999999999.log", b"orphan") catch {
    _ => ()
  }
  let mut raised = false
  ignore(@backend_native.restore_log_dir(bak, rst)) catch {
    _ => raised = true
  }
  assert_true(raised)
  ignore(@backend_native.remove_file(bak + "/9999999999999999.log"))
  // The intact backup still restores.
  assert_true(@backend_native.restore_log_dir(bak, rst) > 0)
  remove_tree(src)
  remove_tree(bak)
  remove_tree(rst)
}

///|
test "incremental backup converges to the source snapshot (6.5)" {
  let src = "/tmp/moonlog-wbtest-converge-src"
  let bak = "/tmp/moonlog-wbtest-converge-bak"
  let rst = "/tmp/moonlog-wbtest-converge-rst"
  remove_tree(src)
  remove_tree(bak)
  remove_tree(rst)
  ignore(@backend_native.ensure_dir(src))
  let log = @backend_native.open_log_dir(src, 200)
  ignore(log.append(b"k", b"v", 1000L))
  log.flush()
  @backend_native.flush_meta(src, log)
  close_log(log)
  @backend_native.write_file(src + "/TTL", b"default 30\n") catch {
    _ => ()
  }
  @backend_native.write_file(src + "/RBAC", b"role=a token=t allow=scan\n") catch {
    _ => ()
  }
  @backend_native.write_file(src + "/BATCHES", b"b1\n") catch {
    _ => ()
  }
  @backend_native.write_file(src + "/AUDIT", b"{\"ts\":1}\n") catch {
    _ => ()
  }
  @backend_native.write_file(src + "/AUDIT.head", b"size=13 tail=deadbeef\n") catch {
    _ => ()
  }
  ignore(@backend_native.ensure_dir(src + "/SELFMON"))
  @backend_native.write_file(src + "/SELFMON/thresholds", b"DISK_WARN_PCT=80\n") catch {
    _ => ()
  }
  ignore(@backend_native.backup_log_dir(src, bak))
  // Everything the source carried was copied.
  assert_true(@backend_native.file_exists(bak + "/TTL"))
  assert_true(@backend_native.file_exists(bak + "/RBAC"))
  assert_true(@backend_native.file_exists(bak + "/BATCHES"))
  assert_true(@backend_native.file_exists(bak + "/AUDIT"))
  assert_true(@backend_native.file_exists(bak + "/AUDIT.head"))
  assert_true(@backend_native.file_exists(bak + "/SELFMON/thresholds"))
  // The operator cancels every policy (and rotates the audit trail away):
  // deletion propagation extends beyond segments — a cancelled policy must
  // not survive in the backup and resurface on the restored copy, where it
  // silently keeps deleting data or changing access.
  ignore(@backend_native.remove_file(src + "/TTL"))
  ignore(@backend_native.remove_file(src + "/RBAC"))
  ignore(@backend_native.remove_file(src + "/BATCHES"))
  ignore(@backend_native.remove_file(src + "/AUDIT"))
  ignore(@backend_native.remove_file(src + "/AUDIT.head"))
  ignore(@backend_native.remove_file(src + "/SELFMON/thresholds"))
  ignore(@backend_native.backup_log_dir(src, bak))
  assert_false(@backend_native.file_exists(bak + "/TTL"))
  assert_false(@backend_native.file_exists(bak + "/RBAC"))
  assert_false(@backend_native.file_exists(bak + "/BATCHES"))
  assert_false(@backend_native.file_exists(bak + "/AUDIT"))
  assert_false(@backend_native.file_exists(bak + "/AUDIT.head"))
  assert_false(@backend_native.file_exists(bak + "/SELFMON/thresholds"))
  // Runtime state the backup never carried is not the propagation's concern.
  assert_true(@backend_native.file_exists(bak + "/MANIFEST"))
  // The restored copy enforces nothing the source no longer does.
  ignore(@backend_native.restore_log_dir(bak, rst))
  assert_false(@backend_native.file_exists(rst + "/TTL"))
  assert_false(@backend_native.file_exists(rst + "/RBAC"))
  // Re-adding at the source propagates forward again.
  @backend_native.write_file(src + "/TTL", b"default 7\n") catch {
    _ => ()
  }
  ignore(@backend_native.backup_log_dir(src, bak))
  assert_true(@backend_native.file_exists(bak + "/TTL"))
  remove_tree(src)
  remove_tree(bak)
  remove_tree(rst)
}

///|
test "tier policy roundtrips an explicit warm 0 (M214)" {
  let dir = "/tmp/moonlog-wbtest-tier-warm0"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let cold = "/tmp/moonlog-wbtest-tier-warm0-cold"
  // First setup without --warm: load default of 1 (backwards compatible).
  save_tier_policy(dir, cold, requested_warm((None : String?)))
  assert_eq(load_tier_policy(dir), (cold, 1L))
  // An explicit --warm 0 must persist as 0 — the old save dropped the
  // second line at 0, silently degrading every rolled segment to warm.
  save_tier_policy(dir, cold, requested_warm(Some("0")))
  assert_eq(load_tier_policy(dir), (cold, 0L))
  // Updating without --warm keeps the persisted 0.
  save_tier_policy(dir, cold, requested_warm((None : String?)))
  assert_eq(load_tier_policy(dir), (cold, 0L))
  // Explicit positive values and the off reset keep working.
  save_tier_policy(dir, cold, requested_warm(Some("3")))
  assert_eq(load_tier_policy(dir), (cold, 3L))
  save_tier_policy(dir, "off", requested_warm(Some("0")))
  assert_eq(load_tier_policy(dir), ("", 0L))
  remove_tree(dir)
  remove_tree(cold)
}

///|
test "parse_ts_arg accepts epoch ms and ISO-8601 (M216)" {
  // Plain integers stay epoch milliseconds (historical format).
  assert_eq(parse_ts_arg("since", "0"), 0L)
  assert_eq(parse_ts_arg("since", "1794458520000"), 1794458520000L)
  // ISO-8601 date-time with Z; bare dates are midnight UTC (2.3).
  assert_eq(parse_ts_arg("since", "2026-11-12T08:02:00Z"), 1794470520000L)
  assert_eq(parse_ts_arg("until", "2026-11-12"), 1794441600000L)
  // Junk still fails with the option-naming error.
  let mut raised = false
  ignore(parse_ts_arg("since", "not-a-time")) catch {
    _ => raised = true
  }
  assert_true(raised)
}

///|
test "parse_duration_ms: plain numbers stay raw, time-unit suffixes scale to ms (5.5 sixth round)" {
  // Plain numbers keep their raw value (dashboards treat the field as ms).
  assert_eq(parse_duration_ms("42"), Some(42.0))
  assert_eq(parse_duration_ms("0.5"), Some(0.5))
  assert_eq(parse_duration_ms("-7.25"), Some(-7.25))
  // Unit suffixes scale into milliseconds; sub-ms units divide so the
  // result is the correctly-rounded nearest double (950 * 0.001 would
  // drift into 0.9500000000000001, 950 / 1000.0 is exactly 0.95).
  assert_eq(parse_duration_ms("42ms"), Some(42.0))
  assert_eq(parse_duration_ms("1.2s"), Some(1200.0))
  assert_eq(parse_duration_ms("1.5 s"), Some(1500.0))
  assert_eq(parse_duration_ms("250us"), Some(0.25))
  // Both micro-sign spellings (U+00B5 micro sign, U+03BC greek mu).
  assert_eq(parse_duration_ms("950µs"), Some(0.95))
  assert_eq(parse_duration_ms("950μs"), Some(0.95))
  assert_eq(parse_duration_ms("1200ns"), Some(0.0012))
  // Whitespace around the number survives.
  assert_eq(parse_duration_ms(" 42ms "), Some(42.0))
  assert_eq(parse_duration_ms("42 ms"), Some(42.0))
  // Unknown suffixes and bare units stay dropped — guessing a dimension
  // ("KB"? a bare "m" for minutes?) would poison the quantiles worse than
  // omitting the sample.
  assert_eq(parse_duration_ms("42MS"), None)
  assert_eq(parse_duration_ms("42 seconds"), None)
  assert_eq(parse_duration_ms("42KB"), None)
  assert_eq(parse_duration_ms("ms"), None)
  assert_eq(parse_duration_ms("s"), None)
  assert_eq(parse_duration_ms("abc"), None)
  assert_eq(parse_duration_ms(""), None)
}

///|
test "audit_prev_hash re-reads the tail when another process grew the file (6.3 fourth pass)" {
  let dir = "/tmp/moonlog-wbtest-audit-h3"
  remove_tree(dir)
  audit_log(dir, "local", "query", "allow", "t1")
  let base = audit_path(dir)
  let first = audit_prev_hash(base)
  // Simulate another process (the HTTP gateway or an operator CLI) appending
  // to the same AUDIT: the file grew under us, so the cached tail is stale
  // and linking to it would make the next verify report a chain nobody
  // broke. The size probe must force a re-read.
  let foreign = @utf8.encode(
    "{\"ts\":1,\"actor\":\"other\",\"action\":\"query\",\"decision\":\"allow\",\"target\":\"x\",\"prev\":\"00000000\"}\n",
  )
  ignore(@backend_native.append_file(base, foreign) catch { _ => () })
  let second = audit_prev_hash(base)
  assert_true(first != second)
  assert_eq(
    second,
    crc32_hex(@core.crc32(@core.slice(foreign, 0, foreign.length() - 1))),
  )
  // Unchanged size: the cache stays the O(1) path and returns the same hex.
  assert_eq(audit_prev_hash(base), second)
  remove_tree(dir)
}

///|
test "audit_chain_stats reports row count and last-row crc (6.3 fourth pass)" {
  let dir = "/tmp/moonlog-wbtest-audit-stats"
  remove_tree(dir)
  audit_log(dir, "local", "query", "allow", "t1")
  audit_log(dir, "local", "stats", "allow", "t2")
  audit_log(dir, "local", "backup", "allow", "t3")
  let base = audit_path(dir)
  let (broken, rows, tail) = audit_chain_stats(base)
  assert_eq(broken, -1)
  assert_eq(rows, 3L)
  // The last-row crc equals the row pinned by an anchor at the file's
  // current extent (the anchor's byte offset marks that row's end).
  let size = @backend_native.file_size(base)
  assert_eq(
    tail,
    audit_anchor_pinned_crc(@backend_native.read_file(base), size),
  )
  // An offset past the end (or zero) pins nothing — an anchor claiming bytes
  // the file no longer has is exactly the truncation evidence.
  assert_eq(
    audit_anchor_pinned_crc(@backend_native.read_file(base), size + 1L),
    "",
  )
  assert_eq(audit_anchor_pinned_crc(@backend_native.read_file(base), 0L), "")
  remove_tree(dir)
}

///|
test "audit pin log: bump appends pins that track the trail (6.3 fourth pass)" {
  let dir = "/tmp/moonlog-wbtest-audit-anchor"
  remove_tree(dir)
  // First append: one pin at the file's extent right after the append.
  audit_log(dir, "local", "query", "allow", "t1")
  let base = audit_path(dir)
  let (_, rows, tail) = audit_chain_stats(base)
  let pins = audit_anchor_pins(base)
  assert_eq(pins.length(), 1)
  assert_eq(pins[0].0, @backend_native.file_size(base))
  assert_eq(pins[0].1, tail)
  assert_eq(rows, 1L)
  // A second append appends a second pin: sizes strictly grow, each pin
  // re-derives against the trail.
  audit_log(dir, "local", "stats", "allow", "t2")
  let pins2 = audit_anchor_pins(base)
  assert_eq(pins2.length(), 2)
  assert_true(pins2[1].0 > pins2[0].0)
  let data2 = @backend_native.read_file(base)
  for i in 0..<pins2.length() {
    assert_eq(audit_anchor_pinned_crc(data2, pins2[i].0), pins2[i].1)
  }
  // The pin log travels with the trail under its AUDIT.* name.
  assert_true(@backend_native.file_exists(base + ".head"))
  remove_tree(dir)
}

///|
test "audit pin log flags tail truncation, rewrite and survives later appends (6.3 fourth pass)" {
  let dir = "/tmp/moonlog-wbtest-audit-tamper"
  remove_tree(dir)
  audit_log(dir, "local", "query", "allow", "t1")
  audit_log(dir, "local", "stats", "allow", "t2")
  let base = audit_path(dir)
  let data = @backend_native.read_file(base)
  let (all_rows, _) = split_complete_lines(data, true)
  assert_eq(all_rows.length(), 2)
  let pins = audit_anchor_pins(base)
  assert_eq(pins.length(), 2)
  // Shape 1 — truncate the last row: the chain stays intact (this is the
  // blind spot M210's line-level and chain checks share) but the second pin
  // reaches past the file end.
  let mut kept : Bytes = b""
  for i in 0..<(all_rows.length() - 1) {
    kept = kept + all_rows[i] + b"\n"
  }
  @backend_native.write_file(base, kept) catch {
    _ => ()
  }
  let data1 = @backend_native.read_file(base)
  let (broken1, rows1, _) = audit_chain_stats(base)
  assert_eq(broken1, -1)
  assert_eq(rows1, 1L)
  assert_true(data1.length() < pins[1].0.to_int())
  assert_eq(audit_anchor_pinned_crc(data1, pins[1].0), "")
  // Shape 2 — rewrite the last row keeping its row count and prev link,
  // then let the next legitimate event append on top: the chain re-verifies
  // (its next append links to the rewritten row) and a single overwrite
  // anchor would be washed out — but the pin log is append-only, so pin #2
  // still pins the pre-tamper extent and fails the re-derivation.
  @backend_native.write_file(base, data) catch {
    _ => ()
  }
  let data2 = @backend_native.read_file(base)
  let (rows_all, _) = split_complete_lines(data2, true)
  let s = @utf8.decode_lossy(rows_all[1])
  let tampered_line = s[0:s.length() - 1].to_owned() + ",\"tampered\":true}"
  let rewritten = @utf8.decode_lossy(rows_all[0]) + "\n" + tampered_line + "\n"
  @backend_native.write_file(base, @utf8.encode(rewritten)) catch {
    _ => ()
  }
  audit_log(dir, "local", "backup", "allow", "t3")
  let (broken2, rows2, _) = audit_chain_stats(base)
  assert_eq(broken2, -1)
  assert_eq(rows2, 3L)
  let pins2 = audit_anchor_pins(base)
  assert_eq(pins2.length(), 3)
  let data3 = @backend_native.read_file(base)
  // Pin #1 (over row 1, untouched) still verifies...
  assert_eq(audit_anchor_pinned_crc(data3, pins2[0].0), pins2[0].1)
  // ...while pin #2 (over the pre-tamper row 2) no longer re-derives: the
  // tampered row replaced the pinned one, exactly the evidence the chain
  // cannot produce on its own.
  assert_true(audit_anchor_pinned_crc(data3, pins2[1].0) != pins2[1].1)
  remove_tree(dir)
}

///|
test "selfmon percentage thresholds reject out-of-range values (6.4 fourth pass)" {
  let cfg : @hashmap.HashMap[String, Int64] = @hashmap.HashMap::HashMap([])
  // A hand-typed DISK_WARN_PCT=150 can never fire (used tops out at 100) —
  // it used to take effect verbatim and silently disarm the disk dimension.
  cfg.set("DISK_WARN_PCT", 150L)
  assert_eq(selfmon_threshold_pct(cfg, "DISK_WARN_PCT", 80L), 80L)
  // Negatives are rejected by the loader already; the wrapper holds the
  // same floor for env-var-sourced values.
  cfg.set("DISK_WARN_PCT", -5L)
  assert_eq(selfmon_threshold_pct(cfg, "DISK_WARN_PCT", 80L), 80L)
  // A legal value survives untouched.
  cfg.set("DISK_WARN_PCT", 95L)
  assert_eq(selfmon_threshold_pct(cfg, "DISK_WARN_PCT", 80L), 95L)
  // Failure-rate warn shares the domain (the gauge caps at 100).
  cfg.set("FAIL_RATE_WARN_PCT", 120L)
  assert_eq(selfmon_threshold_pct(cfg, "FAIL_RATE_WARN_PCT", 50L), 50L)
  // cursor polling is a data read: its failures belong in the numerator and
  // its allows in the denominator — the one audited read command that was
  // missing from the whitelist, so cursor breakage read as "too healthy".
  assert_true(selfmon_is_query_cmd("cursor"))
  assert_true(selfmon_is_query_cmd("cursor-lag"))
  assert_false(selfmon_is_query_cmd("export-jsonl"))
}

///|
test "selfmon snapshot reader counts corrupt snapshot files (6.4 fourth pass)" {
  let dir = "/tmp/moonlog-wbtest-selfmon-snap"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir + "/SELFMON"))
  // No snapshot at all: no writer has reported — ok, zero corrupt.
  let (w0, ts0, _, _, _, c0) = selfmon_latest_snapshot(dir)
  assert_eq(w0, "")
  assert_eq(ts0, -1L)
  assert_eq(c0, 0)
  // A crash mid-write leaves a truncated snapshot: the file exists but
  // cannot be parsed — corrupt, not "no writer".
  @backend_native.write_file(dir + "/SELFMON/http.json", b"{\"ts\":") catch {
    _ => ()
  }
  let (_, ts1, _, _, _, c1) = selfmon_latest_snapshot(dir)
  assert_eq(ts1, -1L)
  assert_eq(c1, 1)
  // Parses but carries no timestamp: not usable either.
  @backend_native.write_file(
    dir + "/SELFMON/http.json",
    b"{\"writer\":\"http\",\"pending\":7}",
  ) catch {
    _ => ()
  }
  let (_, ts2, _, _, _, c2) = selfmon_latest_snapshot(dir)
  assert_eq(ts2, -1L)
  assert_eq(c2, 1)
  // One intact snapshot alongside a corrupt one: the gauge works from the
  // intact file and the corrupt count is reported alongside.
  let now = now_ms()
  @backend_native.write_file(
    dir + "/SELFMON/http.json",
    @utf8.encode(
      "{\"ts\":" +
      now.to_string() +
      ",\"writer\":\"http\",\"pending\":12,\"head_lag_ms\":30,\"backlog_alerts\":0}",
    ),
  ) catch {
    _ => ()
  }
  @backend_native.write_file(dir + "/SELFMON/http2.json", b"garbage") catch {
    _ => ()
  }
  let (w3, ts3, p3, _, _, c3) = selfmon_latest_snapshot(dir)
  assert_eq(w3, "http")
  assert_eq(ts3, now)
  assert_eq(p3, 12L)
  assert_eq(c3, 1)
  remove_tree(dir)
}

///|
test "selfmon error trim keeps unparseable rows (6.4 fourth pass)" {
  let dir = "/tmp/moonlog-wbtest-selfmon-trim"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let now = now_ms()
  // One in-window good row, one crash-truncated row (no readable ts), one
  // out-of-window good row.
  let body = "{\"ts\":" +
    now.to_string() +
    ",\"cmd\":\"query\",\"error\":\"boom\"}\n{\"ts\" truncated mid crash\n{\"ts\":123,\"cmd\":\"query\",\"error\":\"old\"}\n"
  @backend_native.write_file(dir + "/SELFMON_ERRORS", @utf8.encode(body)) catch {
    _ => ()
  }
  selfmon_trim_errors(dir, now - 1000L, 1L)
  let kept = @utf8.decode_lossy(
    @backend_native.read_file(dir + "/SELFMON_ERRORS"),
  )
  assert_true(kept.contains("boom"))
  assert_true(kept.contains("truncated"))
  assert_false(kept.contains("old"))
  remove_tree(dir)
}

///|
test "drill audit reconciliation covers the pin log (6.5 fifth pass)" {
  let bak = "/tmp/moonlog-wbtest-drill-head-bak"
  let rst = "/tmp/moonlog-wbtest-drill-head-rst"
  remove_tree(bak)
  remove_tree(rst)
  ignore(@backend_native.ensure_dir(bak))
  ignore(@backend_native.ensure_dir(rst))
  let trail = b"{\"ts\":1,\"actor\":\"local\",\"action\":\"query\"}\n"
  let head = b"size=39 tail=abc12345\n"
  @backend_native.write_file(bak + "/AUDIT", trail) catch {
    _ => ()
  }
  @backend_native.write_file(bak + "/AUDIT.head", head) catch {
    _ => ()
  }
  // Identical on both sides: ok.
  @backend_native.write_file(rst + "/AUDIT", trail) catch {
    _ => ()
  }
  @backend_native.write_file(rst + "/AUDIT.head", head) catch {
    _ => ()
  }
  assert_eq(drill_audit_check(bak, rst), "ok")
  // A backup that lost the pin log while the restored copy carries one:
  // mismatch — without the pin log the restored trail's tail is unprovable,
  // and the old chain-walk-only set read that state as a clean drill.
  ignore(@backend_native.remove_file(bak + "/AUDIT.head"))
  assert_eq(drill_audit_check(bak, rst), "mismatch")
  // The pin log never enters the chain walk (size=/tail= lines are not
  // chain rows) — reconciliation and walk stay separate sets.
  @backend_native.write_file(bak + "/AUDIT.head", head) catch {
    _ => ()
  }
  assert_true(drill_audit_chain_ok(bak))
  assert_true(drill_audit_chain_ok(rst))
  remove_tree(bak)
  remove_tree(rst)
}

///|
test "option word in a positional slot is rejected loudly (6.5 fifth pass, H1)" {
  // The historic shape: `backup <dir> --json` took "--json" as the output
  // path and silently materialized a repo-root directory named `--json`.
  let mut raised = false
  ignore(reject_option_as_positional("backup", "--json", "dst")) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => {
          raised = true
          assert_true(msg.contains("missing <dst> for backup"))
        }
        _ => ()
      }
  }
  assert_true(raised)
  // Every guarded slot rejects any option-shaped word, not just --json.
  raised = false
  ignore(reject_option_as_positional("purge", "--all", "prefix")) catch {
    _ => raised = true
  }
  assert_true(raised)
  // A real path passes untouched.
  ignore(reject_option_as_positional("backup", "/tmp/real-dst", "dst"))
}

///|
test "purge clears consumer cursors it renumbers (6.6)" {
  let dir = "/tmp/moonlog-wbtest-purge-cursor"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(dir, 200)
  ignore(log.append(@utf8.encode("a/1"), b"v1", 1000L))
  ignore(log.append(@utf8.encode("a/2"), b"v2", 1001L))
  ignore(log.append(@utf8.encode("b/1"), b"v3", 1002L))
  log.flush()
  @backend_native.flush_meta(dir, log)
  close_log(log)
  // Consumers parked past the soon-to-be-renumbered end: the default cursor
  // and a named one. Purge compacts 3 records down to 1, so a surviving
  // position 2/3 would point past the new end and silently skip the
  // renumbered b/1 (new offset 0) plus everything written after it — the
  // old report claimed `cursors_reset:true` without touching a file.
  @backend_native.save_cursor(dir, (2 : UInt64))
  @backend_native.save_named_cursor(dir, "worker", (3 : UInt64))
  cmd_purge(dir, "a/", (None : String?), false, false)
  assert_false(@backend_native.file_exists(@backend_native.cursor_path(dir)))
  assert_false(@backend_native.file_exists(dir + "/CURSOR.worker"))
  // A purge that matches nothing skips compaction entirely: the offset
  // space is untouched and committed cursors survive intact.
  @backend_native.save_cursor(dir, (1 : UInt64))
  cmd_purge(dir, "nonexistent/", (None : String?), false, false)
  assert_true(@backend_native.file_exists(@backend_native.cursor_path(dir)))
  assert_eq(@backend_native.load_cursor(dir), (1 : UInt64))
  remove_tree(dir)
}

///|
test "compact rewrites clear cursors, import keeps them (6.6)" {
  let dir = "/tmp/moonlog-wbtest-compact-cursor"
  let blob = dir + "-blob.bin"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(dir, 200)
  ignore(log.append(b"k1", b"v1", 1000L))
  ignore(log.append(b"k2", b"v2", 1001L))
  log.flush()
  @backend_native.flush_meta(dir, log)
  close_log(log)
  // compact replays the live snapshot into a renumbered offset space: the
  // cursor must go, or a consumer parked at 1 skips the rewritten records.
  @backend_native.save_cursor(dir, (1 : UInt64))
  cmd_compact(dir)
  assert_false(@backend_native.file_exists(@backend_native.cursor_path(dir)))
  // compact-expired renumbers the same way.
  @backend_native.save_cursor(dir, (1 : UInt64))
  cmd_compact_expired(dir, "3600000")
  assert_false(@backend_native.file_exists(@backend_native.cursor_path(dir)))
  // import_bytes appends after the existing offset space — no renumbering,
  // no cursor loss (the old "offsets renumbered" warning described a
  // rewrite that never happens).
  let src = @backend_native.open_log_dir(dir, 200)
  let data = src.export_bytes()
  @backend_native.flush_meta(dir, src)
  close_log(src)
  @backend_native.write_file(blob, data) catch {
    _ => ()
  }
  @backend_native.save_cursor(dir, (1 : UInt64))
  cmd_import(dir, blob)
  assert_true(@backend_native.file_exists(@backend_native.cursor_path(dir)))
  assert_eq(@backend_native.load_cursor(dir), (1 : UInt64))
  ignore(@backend_native.remove_file(blob))
  remove_tree(dir)
}

///|
test "ttl-expire rewrites a mixed segment and audits the run (3.4)" {
  let dir = "/tmp/moonlog-wbtest-ttl-audit"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let now = now_ms()
  let log = @backend_native.open_log_dir(dir, (1_000_000 : Int64))
  ignore(log.append(b"old", b"level=info message=old", now - 2L * 86_400_000L))
  ignore(log.append(b"new", b"level=error message=new", now))
  @backend_native.flush_meta(dir, log)
  close_log(log)
  @backend_native.write_file(dir + "/TTL", b"default 1\n") catch {
    _ => panic()
  }
  // TTL renumbering clears consumer positions but must keep the ingest
  // source position: that one is a source byte offset, not a log offset.
  @backend_native.save_cursor(dir, (2 : UInt64))
  @backend_native.save_named_cursor(dir, "ingest-src", (1234 : UInt64))
  cmd_ttl_expire(dir, false, false)
  assert_false(@backend_native.file_exists(@backend_native.cursor_path(dir)))
  assert_true(@backend_native.file_exists(dir + "/CURSOR.ingest-src"))
  assert_eq(
    @backend_native.load_named_cursor(dir, "ingest-src"),
    (1234 : UInt64),
  )
  let reopened = @backend_native.open_log_dir(dir, (1_000_000 : Int64))
  assert_eq(reopened.count(), 1)
  match reopened.get((0 : UInt64)) {
    Some(rec) => assert_eq(rec.value, b"level=error message=new")
    None => panic()
  }
  match reopened.get((1 : UInt64)) {
    Some(_) => panic()
    None => ()
  }
  @backend_native.flush_meta(dir, reopened)
  close_log(reopened)
  let audit = @backend_native.read_file(dir + "/TTL_AUDIT")
  let text = @utf8.decode_lossy(audit)
  assert_true(text.contains("\"event\":\"ttl_expire\""))
  assert_true(text.contains("\"segments_rewritten\":1"))
  assert_true(text.contains("\"offsets_renumbered\":true"))
  assert_true(text.contains("\"cursors_cleared\":1"))
  assert_true(text.contains("\"records_expired\":1"))
  assert_true(text.contains("\"prev\":\""))
  // The read-only audit path stays queryable and its chain verifies.
  cmd_ttl_audit(dir, (None : String?), (None : String?), Some("5"), true, true)
  remove_tree(dir)
}

///|
test "replication refuses equal-offset content divergence (3.5)" {
  let p = "/tmp/moonlog-ha-div-p"
  let r = "/tmp/moonlog-ha-div-r"
  remove_tree(p)
  remove_tree(r)
  ignore(@backend_native.ensure_dir(p))
  ignore(@backend_native.ensure_dir(r))
  let plog = @backend_native.open_log_dir(p, (1_000_000 : Int64))
  ignore(plog.append(b"a", b"1", 1L))
  ignore(plog.append(b"b", b"2", 2L))
  @backend_native.flush_meta(p, plog)
  close_log(plog)
  cmd_replicate(p, r, false, false)
  // Both sides now append a third record at offset 2: p has c, r has d. The
  // counts match, so the old offset-only guard would let the mirror overwrite
  // d with c without a word.
  let p2 = @backend_native.open_log_dir(p, (1_000_000 : Int64))
  ignore(p2.append(b"c", b"3", 3L))
  @backend_native.flush_meta(p, p2)
  close_log(p2)
  let r2 = @backend_native.open_log_dir(r, (1_000_000 : Int64))
  ignore(r2.append(b"d", b"4", 4L))
  @backend_native.flush_meta(r, r2)
  close_log(r2)
  match ha_prefix_diverged(p, r) {
    Some(true) => ()
    _ => panic()
  }
  let mut refused = false
  ignore(replicate_pass(p, r)) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => {
          refused = true
          assert_true(msg.contains("diverge"))
        }
        _ => ()
      }
  }
  assert_true(refused)
  let r3 = @backend_native.open_log_dir(r, (1_000_000 : Int64))
  match r3.get((2 : UInt64)) {
    Some(rec) => assert_eq(rec.value, b"4")
    None => panic()
  }
  close_log(r3)
  // Rebalance is the explicit "new primary wins" path: it overwrites p and
  // reports the overlap divergence (helper observable) instead of pretending
  // only trailing offsets differed.
  cmd_ha_rebalance(p, r, false)
  match ha_prefix_diverged(p, r) {
    Some(false) => ()
    _ => panic()
  }
  let p3 = @backend_native.open_log_dir(p, (1_000_000 : Int64))
  match p3.get((2 : UInt64)) {
    Some(rec) => assert_eq(rec.value, b"4")
    None => panic()
  }
  close_log(p3)
  remove_tree(p)
  remove_tree(r)
}

///|
test "HA probes a mounted but unreadable primary and fails over (3.5)" {
  let p = "/tmp/moonlog-ha-bad-p"
  let r = "/tmp/moonlog-ha-bad-r"
  let active = "/tmp/moonlog-ha-bad-active"
  remove_tree(p)
  remove_tree(r)
  ignore(@backend_native.remove_file(active))
  ignore(@backend_native.ensure_dir(p))
  ignore(@backend_native.ensure_dir(r))
  // The directory and its mount exist, but the MANIFEST is torn: file_exists
  // alone still calls this node alive and the failover used to refuse.
  @backend_native.write_file(p + "/MANIFEST", b"torn") catch {
    _ => panic()
  }
  assert_true(@backend_native.file_exists(p))
  assert_false(ha_probe(p))
  assert_true(ha_probe(r))
  // Replication must not mirror an unreadable source over a healthy replica.
  let mut refused = false
  ignore(replicate_pass(p, r)) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => {
          refused = true
          assert_true(msg.contains("unreadable"))
        }
        _ => ()
      }
  }
  assert_true(refused)
  cmd_ha_failover(p, r, Some(active), [], false, false)
  let (r_role, _, _) = load_ha_state(r)
  match r_role {
    Some(role) => assert_eq(role, "primary")
    None => panic()
  }
  // The stable active link resolves to the promoted replica.
  let (a_role, _, _) = load_ha_state(active)
  match a_role {
    Some(role) => assert_eq(role, "primary")
    None => panic()
  }
  ignore(@backend_native.remove_file(active))
  remove_tree(p)
  remove_tree(r)
}

///|
test "inverted sidecar rebuilds after the active segment grows (4.1)" {
  let dir = "/tmp/moonlog-wbtest-inv-fresh"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(dir, (1_000_000 : Int64))
  ignore(log.append(b"r1", b"message=alpha", 1L))
  @backend_native.flush_meta(dir, log)
  let seg = log.segments[0]
  ensure_seg_inv(dir, seg, 2, active=true)
  match seg.inv_index {
    Some(ix) => assert_true(ix.terms.get(b"alpha") is Some(_))
    None => panic()
  }
  // Grow the same active segment after the sidecar was written; the next
  // indexed search must not keep serving the old term table.
  @backend_native.sleep_ms(2)
  ignore(log.append(b"r2", b"message=beta 订单创建", 2L))
  @backend_native.flush_meta(dir, log)
  ensure_seg_inv(dir, seg, 2, active=true)
  match seg.inv_index {
    Some(ix) => {
      assert_true(ix.terms.get(b"beta") is Some(_))
      assert_true(ix.terms.get(b"订") is Some(_))
    }
    None => panic()
  }
  // The active segment never persists a sidecar; it is rebuilt per query.
  assert_false(@backend_native.has_segment_inv(dir, seg.base_offset))
  for s in log.segments {
    s.writer.close()
  }
  remove_tree(dir)
}

///|
test "until-only degrades to a window ending at until (4.3)" {
  let win = query_window_ms() catch { _ => panic() }
  let (lo, hi) = resolve_time_window(
    "query",
    (None : String?),
    Some("2000"),
    false,
    true,
  ) catch {
    _ => panic()
  }
  assert_eq(hi, 2000L)
  assert_eq(lo, 2000L - win)
  // A bounded --until also satisfies --require-time; only supplying neither
  // bound is rejected.
  let (lo2, hi2) = resolve_time_window(
    "query",
    (None : String?),
    Some("2000"),
    true,
    true,
  ) catch {
    _ => panic()
  }
  assert_eq(lo2, 2000L - win)
  assert_eq(hi2, 2000L)
  let mut raised = false
  ignore(
    resolve_time_window("query", (None : String?), (None : String?), true, true),
  ) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => {
          raised = true
          assert_true(msg.contains("--until"))
        }
        _ => ()
      }
  }
  assert_true(raised)
  // --since 0 remains the explicit full-history form.
  let (lo3, hi3) = resolve_time_window(
    "query",
    Some("0"),
    (None : String?),
    true,
    true,
  ) catch {
    _ => panic()
  }
  assert_eq(lo3, 0L)
  assert_eq(hi3, TS_MAX)
}

///|
test "context rejects negative sides and missing auto correlation (4.4)" {
  let dir = "/tmp/moonlog-wbtest-context"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(dir, (1_000_000 : Int64))
  ignore(log.append(b"k", b"message=no-trace", 1L))
  @backend_native.flush_meta(dir, log)
  for s in log.segments {
    s.writer.close()
  }
  let mut neg = false
  ignore(
    cmd_context(dir, "0", Some("-1"), None, None, None, None, false, true, None),
  ) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => {
          neg = true
          assert_true(msg.contains("before"))
        }
        _ => ()
      }
  }
  assert_true(neg)
  let mut auto = false
  ignore(
    cmd_context(
      dir,
      "0",
      None,
      None,
      Some("auto"),
      None,
      None,
      false,
      true,
      None,
    ),
  ) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => {
          auto = true
          assert_true(msg.contains("trace_id"))
        }
        _ => ()
      }
  }
  assert_true(auto)
  remove_tree(dir)
}

///|
test "follow once consumes filtered records and advances the cursor (4.5)" {
  let dir = "/tmp/moonlog-wbtest-follow"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(dir, (1_000_000 : Int64))
  ignore(log.append(b"svc-a", b"level=info msg=needle", 1L))
  ignore(log.append(b"svc-a", b"level=error msg=other", 2L))
  @backend_native.flush_meta(dir, log)
  for s in log.segments {
    s.writer.close()
  }
  @backend_native.save_named_cursor(dir, "follow-probe", (0 : UInt64))
  // Neither record passes --match needle AND --level-min error, yet the
  // filtered stream must consume them: a committing follower that stalled
  // at the first filtered record would replay the backlog forever.
  cmd_follow(
    dir,
    "-",
    true,
    true,
    false,
    Some("follow-probe"),
    Some("needle"),
    Some("error"),
    None,
    false,
    false,
  )
  assert_eq(
    @backend_native.load_named_cursor(dir, "follow-probe"),
    (2 : UInt64),
  )
  // Resuming from the cursor with nothing new must be a no-op, not a
  // rewind or an extra commit.
  cmd_follow(
    dir,
    "-",
    true,
    true,
    false,
    Some("follow-probe"),
    Some("needle"),
    Some("error"),
    None,
    false,
    false,
  )
  assert_eq(
    @backend_native.load_named_cursor(dir, "follow-probe"),
    (2 : UInt64),
  )
  // A record that passes both filters still advances it to the new end.
  let log2 = @backend_native.open_log_dir(dir, (1_000_000 : Int64))
  ignore(log2.append(b"svc-a", b"level=error msg=needle", 3L))
  @backend_native.flush_meta(dir, log2)
  for s in log2.segments {
    s.writer.close()
  }
  cmd_follow(
    dir,
    "-",
    true,
    true,
    false,
    Some("follow-probe"),
    Some("needle"),
    Some("error"),
    None,
    false,
    false,
  )
  assert_eq(
    @backend_native.load_named_cursor(dir, "follow-probe"),
    (3 : UInt64),
  )
  remove_tree(dir)
}

///|
test "limit cap parsing refuses typos that disarm the result cap (4.6)" {
  assert_eq(parse_limit_cap(Some("5")), 5)
  assert_eq(parse_limit_cap(Some("-1")), -1)
  assert_eq(parse_limit_cap(Some("0")), 0)
  let mut bad = ""
  ignore(parse_limit_cap(Some("-2"))) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => bad = msg
        _ => ()
      }
  }
  assert_true(bad.contains("limit"))
  assert_true(bad.contains("-1"))
  let mut malformed = ""
  ignore(parse_limit_cap(Some("ten"))) catch {
    e =>
      match e {
        @io.IoError::Invalid(msg) => malformed = msg
        _ => ()
      }
  }
  assert_true(malformed.contains("invalid limit"))
}

///|
test "scan guard trips the budget on the record that exceeds it (4.6)" {
  // A single big record must stop the scan immediately, not at the next
  // 512-record sampling tick (which would decode 511 more past the breaker).
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: 0L,
    budget: 100L,
    scanned: 0L,
    segs: 0,
  }
  let scan_g : ScanGuard = {
    qg,
    seen: 0,
    win_bytes: 0L,
    abort: (None : String?),
  }
  // 60 bytes is inside the budget: the record passes, no abort yet.
  assert_true(scan_g.tick(10, 50))
  assert_true(scan_g.abort is None)
  // The next 60 bytes cross the 100-byte budget on record two.
  assert_false(scan_g.tick(10, 50))
  match scan_g.abort {
    Some(m) => assert_true(m.contains("scan budget exceeded"))
    None => panic()
  }
  // A generous budget keeps the same records flowing.
  let qg2 : QueryGuard = {
    t0: now_ms(),
    timeout: 0L,
    budget: 10_000L,
    scanned: 0L,
    segs: 0,
  }
  let scan_g2 : ScanGuard = {
    qg: qg2,
    seen: 0,
    win_bytes: 0L,
    abort: (None : String?),
  }
  assert_true(scan_g2.tick(100, 900))
  assert_true(scan_g2.abort is None)
}

///|
fn test_ingest_options() -> IngestOptions {
  {
    format: "lines",
    key_bytes: b"log",
    field_bytes: b"key",
    key_field_explicit: false,
    value_field_bytes: b"",
    ts_field_bytes: (None : Bytes?),
    template_bytes: (None : Bytes?),
    batch_n: 256,
    idempotent: false,
    dedup_field_bytes: (None : Bytes?),
    sampling: (None : @core.SamplingConfig?),
    from_bytes: (None : Int64?),
    schema: false,
    clock_skew_ms: 0L,
    clock_skew_field_bytes: (None : Bytes?),
    mask: false,
    mask_extra: [],
    meta_bytes: (None : Bytes?),
    partition_ms: 0L,
    skip_quota: false,
    skip_scope: false,
    sync: @log.SyncPolicy::Never,
  }
}

///|
test "fifo source validation rejects non-pipes (1.1)" {
  let base = "/tmp/moonlog-wbtest-fifo-source"
  remove_tree(base)
  ignore(@backend_native.ensure_dir(base))
  let regular = base + "/regular.log"
  @backend_native.write_file(regular, b"x\n") catch {
    _ => ()
  }
  assert_eq(
    fifo_source_error(regular),
    Some("source is not a FIFO (--fifo expects a named pipe): " + regular),
  )
  assert_eq(fifo_source_error(base), Some("source is a directory: " + base))
  let missing = base + "/missing"
  assert_eq(
    fifo_source_error(missing),
    Some("source FIFO not found: " + missing),
  )
  let pipe = base + "/pipe"
  assert_true(@backend_native.mkfifo(pipe, 438))
  assert_eq(fifo_source_error(pipe), (None : String?))
  // A regular file must never enter the subscription loop: every EOF would
  // reopen it at offset 0 and duplicate the whole file forever.
  remove_tree(base)
}

///|
test "offline batch import streams across a chunk boundary (1.1)" {
  let dir = "/tmp/moonlog-wbtest-ingest-stream"
  let src = dir + "-src.log"
  remove_tree(dir)
  remove_tree(src)
  ignore(@backend_native.ensure_dir(dir))
  let line = "abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz\n"
  // 63-byte lines: the 4MB chunk boundary cuts through a line, so a chunked
  // reader must carry its tail into the next chunk instead of dropping it.
  let full = INGEST_CHUNK.to_int() / 63 + 2
  let sb = StringBuilder()
  for i in 0..<full {
    sb.write_string(line)
    ignore(i)
  }
  sb.write_string("tail-without-newline")
  @backend_native.write_file(src, @utf8.encode(sb.to_string())) catch {
    _ => ()
  }
  cmd_ingest(dir, src, false, false, test_ingest_options(), None, None)
  let log = @backend_native.open_log_dir(dir, 200)
  assert_eq(log.next_offset().to_int(), full + 1)
  close_log(log)
  // The cursor advanced past every consumed byte, including the tail line.
  assert_eq(
    @backend_native.load_named_cursor(
      dir,
      ingest_cursor_name(src, (None : String?)),
    ).to_int(),
    @backend_native.file_size(src).to_int(),
  )
  // A replay of the same batch adds nothing.
  cmd_ingest(dir, src, false, false, test_ingest_options(), None, None)
  let log2 = @backend_native.open_log_dir(dir, 200)
  assert_eq(log2.next_offset().to_int(), full + 1)
  close_log(log2)
  remove_tree(src)
  remove_tree(dir)
}

///|
test "backlog threshold and byte alert scaling stay reachable (1.3)" {
  // A threshold at/above capacity can never be crossed: clamp to capacity-1
  // (or 0 for a one-line queue) so a full queue still alerts.
  assert_eq(effective_backlog_threshold(5000, 50), 49)
  assert_eq(effective_backlog_threshold(50, 100000), 50)
  assert_eq(effective_backlog_threshold(1, 1), 0)
  assert_eq(effective_backlog_threshold(0, 1), 0)
  // Negative values pass through to the startup validation.
  assert_eq(effective_backlog_threshold(-1, 10), -1)
  // Byte alert is the same ratio over the byte budget, so a byte-full queue
  // with few large lines does not hide the overload behind the line threshold.
  assert_eq(scaled_alert_bytes(0, 50, 100), 0)
  assert_eq(scaled_alert_bytes(1000, 0, 100), 0)
  assert_eq(scaled_alert_bytes(1000, 50, 100), 500)
  assert_eq(scaled_alert_bytes(100, 50000, 100000), 50)
  assert_eq(scaled_alert_bytes(1, 1, 2), 0)
}

///|
test "dedup state picks up peer writes between windows (1.4)" {
  let dir = "/tmp/moonlog-wbtest-dedup-refresh"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(dir, 200)
  ignore(log.append(b"k", b"v __uid=old", 1000L))
  log.flush()
  @backend_native.flush_meta(dir, log)
  close_log(log)
  let state = load_dedup_state(dir)
  assert_true(state.seen.contains(b"old"))
  // A peer lands a record (and its sidecar row) after our state was built.
  let log2 = @backend_native.open_log_dir(dir, 200)
  ignore(log2.append(b"k2", b"v __uid=peer", 1001L))
  log2.flush()
  @backend_native.flush_meta(dir, log2)
  close_log(log2)
  dedup_append_entries(dir, [(1, b"peer")])
  let log3 = open_log(dir)
  dedup_refresh(state, dir, log3)
  close_log(log3)
  assert_true(state.seen.contains(b"peer"))
  // A sidecar-only row (compacted history) is consumed by the same refresh.
  dedup_append_entries(dir, [(7, b"only-sidecar")])
  let log4 = open_log(dir)
  dedup_refresh(state, dir, log4)
  close_log(log4)
  assert_true(state.seen.contains(b"only-sidecar"))
  remove_tree(dir)
}

///|
test "explicit 100% sampling is observable and rate keep stays meaningful (1.5)" {
  // No sampling flag at all keeps the zero-overhead path.
  let none_cfg = parse_sampling_config(
    (None : String?),
    (None : String?),
    (None : String?),
    (None : String?),
    (None : String?),
  ) catch {
    _ => panic()
  }
  match none_cfg {
    None => ()
    Some(_) => panic()
  }
  // An explicit --sample-rate 100 is a real configuration (keep everything),
  // not "no sampling": /stats must be able to show it.
  let cfg100 = parse_sampling_config(
    (None : String?),
    (None : String?),
    Some("100"),
    (None : String?),
    (None : String?),
  ) catch {
    _ => panic()
  }
  match cfg100 {
    Some(c) => assert_eq(c.sample_rate, 100)
    None => panic()
  }
  // Explicit 0 is valid and means drop everything.
  let cfg0 = parse_sampling_config(
    (None : String?),
    (None : String?),
    Some("0"),
    (None : String?),
    (None : String?),
  ) catch {
    _ => panic()
  }
  match cfg0 {
    Some(c) => assert_eq(c.sample_rate, 0)
    None => panic()
  }
  // When every line was filtered by level/rule, the rate did not drop any:
  // report 100%, not the misleading 0% that looked like the configured rate.
  assert_eq(actual_rate_keep_pct(0, 0), 100)
  assert_eq(actual_rate_keep_pct(5, 5), 50)
  assert_eq(actual_rate_keep_pct(0, 2), 0)
}

///|
test "min_cursor_guard ignores ingest source positions (3.1)" {
  let dir = "/tmp/moonlog-wbtest-cursor-guard"
  remove_tree(dir)
  ignore(@backend_native.ensure_dir(dir))
  assert_eq(min_cursor_guard(dir), (None : UInt64?))
  // Ingest stores its resumable source byte offset in CURSOR.ingest-*.
  @backend_native.save_named_cursor(
    dir,
    "ingest-%2Ftmp%2Fsrc.log",
    (10_000_000 : UInt64),
  ) catch {
    _ => panic()
  }
  assert_eq(min_cursor_guard(dir), (None : UInt64?))
  // A real consumer cursor still protects its segment range.
  @backend_native.save_named_cursor(dir, "consumer-a", (7 : UInt64)) catch {
    _ => panic()
  }
  assert_eq(min_cursor_guard(dir), Some((7 : UInt64)))
  // An explicit ingest --cursor name is distinguishable by its source-tail
  // suffix (consumer cursors are the bare 16-byte position).
  @backend_native.save_named_cursor_tail(
    dir,
    "custom-source",
    (9_000_000 : UInt64),
    b"tail",
  ) catch {
    _ => panic()
  }
  assert_eq(min_cursor_guard(dir), Some((7 : UInt64)))
  // The default consumer cursor participates too.
  @backend_native.save_cursor(dir, (5 : UInt64)) catch {
    _ => panic()
  }
  assert_eq(min_cursor_guard(dir), Some((5 : UInt64)))
  remove_tree(dir)
}

///|
test "trend buckets clamp to UTC starts and negative timestamps (5.1)" {
  assert_eq(trend_bucket_start(0L, "minute"), 0L)
  assert_eq(trend_bucket_start(119_000L, "minute"), 60_000L)
  assert_eq(trend_bucket_start(120_000L, "minute"), 120_000L)
  assert_eq(trend_bucket_start(3_600_000L + 1L, "hour"), 3_600_000L)
  assert_eq(trend_bucket_start(86_400_000L * 3L + 5L, "day"), 86_400_000L * 3L)
  // format_utc has always folded negative timestamps into the epoch; the
  // numeric key must agree or the printed label and the bucket diverge.
  assert_eq(trend_bucket_start(-1L, "minute"), 0L)
  assert_eq(trend_bucket_start(-90_000L, "hour"), 0L)
}

///|
test "integer duration fast path matches parse_double on plain ms (5.1)" {
  assert_eq(parse_duration_int_bytes(b"123"), Some(123.0))
  assert_eq(parse_duration_int_bytes(b"-42"), Some(-42.0))
  assert_eq(parse_duration_int_bytes(b"0"), Some(0.0))
  assert_eq(parse_duration_int_bytes(b"0012"), Some(12.0))
  // Fractions, exponents, units, signs/spaces and over-long integers take
  // the general parser.
  assert_eq(parse_duration_int_bytes(b"12.5"), None)
  assert_eq(parse_duration_int_bytes(b"1e3"), None)
  assert_eq(parse_duration_int_bytes(b"42ms"), None)
  assert_eq(parse_duration_int_bytes(b"+5"), None)
  assert_eq(parse_duration_int_bytes(b""), None)
  assert_eq(parse_duration_int_bytes(b"1234567890123456"), None)
  // The fast value equals the general parser for the same text.
  assert_eq(parse_duration_int_bytes(b"1000"), parse_duration_ms("1000"))
}

///|
test "aggregate KV scan extracts fields in place and falls back safely (5.1)" {
  let svc_slot = @core.canonical_field(b"service")
  let lat_slot = @core.canonical_field(b"latency")
  let (v1, v2, fb) = ctx_scan_kv_two(
    b"level=error service=svc0 latency=42 host=h0",
    Some(b"service"),
    Some(b"latency"),
    svc_slot,
    lat_slot,
  )
  assert_false(fb)
  assert_eq(v1, Some(b"svc0"))
  assert_eq(v2, Some(b"42"))
  // Field names compare case-insensitively without copying.
  let (c1, c2, fb2) = ctx_scan_kv_two(
    b"SERVICE=svc1 LATENCY=7",
    Some(b"service"),
    Some(b"latency"),
    svc_slot,
    lat_slot,
  )
  assert_false(fb2)
  assert_eq(c1, Some(b"svc1"))
  assert_eq(c2, Some(b"7"))
  // The last matching segment wins, same as the pair walk.
  let (e1, _, fb3) = ctx_scan_kv_two(
    b"service=a service=b latency=1",
    Some(b"service"),
    None,
    svc_slot,
    -1,
  )
  assert_false(fb3)
  assert_eq(e1, Some(b"b"))
  // Canonical alias spelling still resolves through the slot.
  let trace_slot = @core.canonical_field(b"trace_id")
  let (t1, _, fb4) = ctx_scan_kv_two(
    b"trace.id=t1 msg=hello",
    Some(b"trace_id"),
    None,
    trace_slot,
    -1,
  )
  assert_false(fb4)
  assert_eq(t1, Some(b"t1"))
  // JSON and quoted values defer to the general flattener.
  let json = b"{\"service\":\"svc3\",\"latency\":5}"
  let (j1, j2, jfb) = ctx_scan_kv_two(
    json,
    Some(b"service"),
    Some(b"latency"),
    svc_slot,
    lat_slot,
  )
  assert_true(jfb)
  assert_eq(j1, None)
  assert_eq(j2, None)
  let (jv1, jv2) = ctx_extract_two_fields(
    ctx_value_fields(json),
    Some(b"service"),
    Some(b"latency"),
  )
  assert_eq(jv1, Some(b"svc3"))
  assert_eq(jv2, Some(b"5"))
  let (q1, _, qfb) = ctx_scan_kv_two(
    b"service=\"svc 4\" latency=9",
    Some(b"service"),
    Some(b"latency"),
    svc_slot,
    lat_slot,
  )
  assert_true(qfb)
  assert_eq(q1, None)
}

///|
test "error templates fold per-request ids but keep words (5.2)" {
  assert_eq(
    @core.normalize_log_template(
      b"ERROR trace 550e8400-e29b-41d4-a716-446655440000 boom",
    ),
    b"ERROR trace <uuid> boom",
  )
  assert_eq(
    @core.normalize_log_template(
      b"ERROR object java.lang.Object@1a2b3c4d failed",
    ),
    b"ERROR object java.lang.Object@<hex> failed",
  )
  // A word made only of hex letters and no digit is still a word.
  assert_eq(
    @core.normalize_log_template(b"ERROR word deadbeef here"),
    b"ERROR word deadbeef here",
  )
}

///|
test "PHP/Ruby frames and stack continuation headers are recognized (5.2)" {
  assert_true(@core.is_stack_frame(b"#0 /app/x.php(10): foo()"))
  assert_true(@core.is_stack_frame(b"#1 {main}"))
  assert_true(@core.is_stack_frame(b"from /app/x.rb:10:in 'foo'"))
  assert_false(@core.is_stack_frame(b"ValueError: bad payload"))
  assert_false(@core.is_stack_frame(b"main.main()"))
  assert_true(cluster_stack_header(b"Traceback (most recent call last):"))
  assert_true(cluster_stack_header(b"panic: boom"))
  assert_false(cluster_stack_header(b"ValueError: bad payload"))
  // A date/time or level prefix starts a new record and closes the stack;
  // the Python exception tail and Go address-less frames do not.
  assert_true(cluster_log_header(b"2026-11-30 ERROR boom"))
  assert_true(cluster_log_header(b"10:00:00 ERROR boom"))
  assert_true(cluster_log_header(b"ERROR boom"))
  assert_false(cluster_log_header(b"ValueError: bad payload"))
  assert_false(cluster_log_header(b"main.main()"))
}

///|
test "percentile of an empty window is zero, not a panic (5.3)" {
  let empty : Array[Double] = []
  assert_eq(pct_of(empty, 0.95), 0.0)
  assert_eq(pct_of(empty, 0.5), 0.0)
  // Nearest-rank on a non-empty window still answers normally.
  assert_eq(pct_of([1.0, 2.0, 3.0], 0.95), 3.0)
}

///|
test "robot webhook body errcode decides delivery (5.4)" {
  assert_true(notify_errcode_zero(b"{\"errcode\":0,\"errmsg\":\"ok\"}"))
  assert_true(notify_errcode_zero(b"{\"errcode\": 0,\"errmsg\":\"ok\"}"))
  // HTTP 200 with a business error is not a delivered notification.
  assert_false(
    notify_errcode_zero(b"{\"errcode\":310000,\"errmsg\":\"invalid token\"}"),
  )
  assert_false(notify_errcode_zero(b"{\"errmsg\":\"ok\"}"))
  assert_false(notify_errcode_zero(b"not json"))
  assert_false(notify_errcode_zero(b""))
}

///|
test "utf8 validation accepts valid sequences and rejects truncated ones (6.6)" {
  let zh = @utf8.encode("中")
  assert_eq(utf8_seq_len_at(zh, 0), 3)
  // A truncated multi-byte sequence is invalid and must be escaped rather
  // than copied raw (a raw byte made the JSONL unparseable).
  assert_eq(utf8_seq_len_at(@core.slice(zh, 0, 1), 0), 0)
  assert_eq(utf8_seq_len_at(@utf8.encode("🚀"), 0), 4)
  assert_eq(utf8_seq_len_at(@utf8.encode("ok"), 0), 1)
}
