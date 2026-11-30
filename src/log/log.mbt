///|
/// A factory that creates a fresh empty segment starting at `base_offset`.
pub type MakeSegment[W, R] = (UInt64) -> @segment.Segment[W, R] raise @io.IoError

///|
/// Durability policy for appends: `Never` leaves flushing to the caller,
/// `Always` fsyncs after every appended record, and `Batch` defers fsync to
/// the end of `append_batch` or an explicit `Log::flush`.
pub(all) enum SyncPolicy {
  Never
  Always
  Batch
}

///|
pub impl Eq for SyncPolicy with fn equal(self, other : SyncPolicy) -> Bool {
  match (self, other) {
    (Never, Never) => true
    (Always, Always) => true
    (Batch, Batch) => true
    _ => false
  }
}

///|
pub extend SyncPolicy with Eq::{equal, not_equal}

///|
/// Align a timestamp to the start of its partition bucket, the epoch-ms
/// interval `[k*unit_ms, (k+1)*unit_ms)`. Timestamps before the epoch and
/// non-positive units clamp to zero (same convention as `format_utc`).
pub fn time_bucket(ts : Int64, unit_ms : Int64) -> Int64 {
  if ts < 0 || unit_ms <= 0 {
    0
  } else {
    ts / unit_ms * unit_ms
  }
}

///|
/// Multi-segment append-only log. Records receive globally monotonic offsets;
/// when the active segment grows past `roll_size` bytes a new segment is
/// created and subsequent records go there. Segments are never modified once
/// rolled over. With `partition_ms` > 0 (time partitioning, 3.1) the append
/// path additionally rolls to a fresh segment whenever a record's time bucket
/// (day / hour) differs from the active segment's bucket, so each bucket gets
/// its own segment run that retention can drop as a unit.
pub(all) struct Log[W, R] {
  mut segments : Array[@segment.Segment[W, R]]
  roll_size : Int64
  mut next_offset : UInt64
  make : MakeSegment[W, R]
  sync : SyncPolicy
  partition_ms : Int64
  mut active_bucket : Int64
  mut index_cache : KeyIndex?
  mut index_builds : Int32
  mut cursor_guard : UInt64?
}

///|
pub fn[W, R] Log::new(
  roll_size : Int64,
  make : MakeSegment[W, R],
  sync~ : SyncPolicy = SyncPolicy::Never,
  partition_ms~ : Int64 = 0,
) -> Log[W, R] {
  {
    segments: [],
    next_offset: 0,
    make,
    roll_size,
    partition_ms,
    active_bucket: -1,
    sync,
    index_cache: None,
    index_builds: 0,
    cursor_guard: None,
  }
}

///|
/// Assemble a log from already-opened, already-recovered segments in
/// increasing `base_offset` order. The next offset continues from the last
/// segment so that subsequent appends remain contiguous. `next_offset`
/// carries the manifest's counter: TTL expiry can leave no segments (or an
/// empty tail) after removing every expired record, and resetting the offset
/// space to 0 would reuse offsets consumers and dedup rows still reference.
pub fn[W, R : @io.LogReader] Log::recover(
  roll_size : Int64,
  make : MakeSegment[W, R],
  segments : Array[@segment.Segment[W, R]],
  sync~ : SyncPolicy = SyncPolicy::Never,
  partition_ms~ : Int64 = 0,
  next_offset~ : UInt64? = None,
) -> Log[W, R] {
  let mut next : UInt64 = (0 : UInt64)
  if segments.length() > 0 {
    next = segments[segments.length() - 1].next_offset
  }
  match next_offset {
    Some(m) => if m > next { next = m }
    None => ()
  }
  // Restore the active bucket from the first record of the last segment so
  // partitioned writes keep filling the same bucket after a reopen.
  let mut bucket : Int64 = -1
  if partition_ms > 0 && segments.length() > 0 {
    let active = segments[segments.length() - 1]
    let first = active.get(active.base_offset) catch { _ => None }
    match first {
      Some(rec) => bucket = time_bucket(rec.timestamp, partition_ms)
      None => ()
    }
  }
  // A committed next_offset beyond the last segment means a TTL rewrite left
  // a gap (or no segment at all). The append path detects that gap and starts
  // a fresh segment at `next`, so an empty segment does not need to be
  // materialized (empty segments are skipped by directory recovery anyway).
  {
    segments,
    roll_size,
    next_offset: next,
    make,
    sync,
    partition_ms,
    active_bucket: bucket,
    index_cache: None,
    index_builds: 0,
    cursor_guard: None,
  }
}

///|
/// Number of segments currently held by this log.
pub fn[W, R] Log::segment_count(self : Log[W, R]) -> Int32 {
  self.segments.length()
}

///|
/// Total number of records across all segments.
pub fn[W, R] Log::count(self : Log[W, R]) -> Int32 {
  let mut total = 0
  for seg in self.segments {
    total = total + seg.record_count
  }
  total
}

///|
/// Offset that the next appended record will receive.
pub fn[W, R] Log::next_offset(self : Log[W, R]) -> UInt64 {
  self.next_offset
}

///|
/// Set the consumer-cursor guard: segments still holding records at or after
/// `Some(g)` are skipped by retention/prune operations so consumers never lose
/// unread data. `None` disables the guard.
pub fn[W, R] Log::set_cursor_guard(self : Log[W, R], g : UInt64?) -> Unit {
  self.cursor_guard = g
}

///|
/// Whether `seg` still holds records the consumer has not committed past.
fn[W, R] Log::segment_guarded(
  self : Log[W, R],
  seg : @segment.Segment[W, R],
) -> Bool {
  match self.cursor_guard {
    Some(g) => seg.base_offset + seg.record_count.to_uint64() > g
    None => false
  }
}

///|
/// Append a record, rolling to a new segment when the current one is full.
/// Returns the assigned logical offset.
pub fn[W : @io.LogWriter, R] Log::append(
  self : Log[W, R],
  key : Bytes,
  value : Bytes,
  timestamp : Int64,
  kind~ : @core.RecordKind = @core.RecordKind::Put,
  do_sync~ : Bool = true,
) -> UInt64 raise @io.IoError {
  let my_bucket = if self.partition_ms > 0 {
    time_bucket(timestamp, self.partition_ms)
  } else {
    self.active_bucket
  }
  let need_new = if self.segments.length() == 0 {
    true
  } else {
    let active = self.segments[self.segments.length() - 1]
    (active.record_count > 0 && active.next_offset < self.next_offset) ||
    (active.record_count > 0 && active.size >= self.roll_size) ||
    (
      self.partition_ms > 0 &&
      active.record_count > 0 &&
      my_bucket != self.active_bucket
    )
  }
  if need_new {
    let seg = (self.make)(self.next_offset)
    self.segments.push(seg)
    self.active_bucket = my_bucket
  } else if self.partition_ms > 0 {
    let active = self.segments[self.segments.length() - 1]
    if active.record_count == 0 {
      self.active_bucket = my_bucket
    }
  }
  let active = self.segments[self.segments.length() - 1]
  let offset = active.append(key, value, timestamp, kind~)
  if do_sync && self.sync is SyncPolicy::Always {
    active.writer.flush()
    active.mark_fsync_clean()
  }
  self.next_offset = offset + (1 : UInt64)
  // Maintain a cached key index incrementally: the new offset is greater
  // than every recorded one, so a put refreshes latest-wins in place and a
  // tombstone drops the key. Structural changes (retention, merge, compact)
  // still invalidate the whole cache.
  match self.index_cache {
    Some(idx) => idx.update(key, offset, kind is @core.RecordKind::Delete)
    None => ()
  }
  offset
}

///|
/// fsync every segment's writer so that all prior appends become durable,
/// including rolled-over segments that `SyncPolicy::Batch` did not fsync
/// individually. A no-op when the log has no segments.
pub fn[W : @io.LogWriter, R] Log::flush(
  self : Log[W, R],
) -> Unit raise @io.IoError {
  for seg in self.segments {
    if seg.fsync_dirty {
      seg.writer.flush()
      seg.mark_fsync_clean()
    }
  }
}

///|
/// Append several records in one call, returning their assigned offsets in the
/// same order. Records are appended independently and each may roll the active
/// segment; a mid-batch IO failure stops the batch but keeps the records
/// already appended. The batch is one commit: under `SyncPolicy::Always` and
/// `SyncPolicy::Batch` a single `flush()` (an fsync of every dirty segment) is
/// issued at the end, instead of one fsync per record. That is the whole point
/// of bulk ingest — per-record appends keep their own `Always` semantics.
pub fn[W : @io.LogWriter, R] Log::append_batch(
  self : Log[W, R],
  records : Array[(Bytes, Bytes, Int64)],
) -> Array[UInt64] raise @io.IoError {
  let offsets : Array[UInt64] = []
  for rec in records {
    let (key, value, timestamp) = rec
    offsets.push(self.append(key, value, timestamp, do_sync=false))
  }
  match self.sync {
    SyncPolicy::Never => ()
    _ => self.flush()
  }
  offsets
}

///|
/// Idempotent append: when the latest live record for `key` already carries
/// the exact same `value`, nothing is written and the existing offset is
/// returned with `false` — a repeated delivery is recognized instead of being
/// re-logged. Any other content (same key with a new value, a new key, or a
/// record after a tombstone) is appended as usual and returned with `true`.
/// The membership check rides the incrementally maintained key index, so it is
/// O(1) per call on the hot path.
pub fn[W : @io.LogWriter, R : @io.LogReader] Log::append_idempotent(
  self : Log[W, R],
  key : Bytes,
  value : Bytes,
  timestamp : Int64,
) -> (Bool, UInt64) raise @io.IoError {
  let index = self.build_key_index()
  match index.latest(key) {
    Some(off) => {
      let prev = self.get(off) catch { _ => None }
      match prev {
        Some(p) => if p.value == value { return (false, off) }
        None => ()
      }
    }
    None => ()
  }
  let off = self.append(key, value, timestamp)
  (true, off)
}

///|
/// Append several records atomically: if any append fails, every record from
/// this batch is discarded. Segments created by the batch are handed to
/// `on_drop` (so the caller can reclaim their files), the previously active
/// segment is truncated back to its pre-batch size and its index, Bloom filter
/// and counters are rebuilt, and the offset space is restored. On success it
/// behaves like `append_batch`.
pub fn[W : @io.LogWriter + @io.LogTruncate, R : @io.LogReader] Log::append_batch_atomic(
  self : Log[W, R],
  records : Array[(Bytes, Bytes, Int64)],
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Array[UInt64] raise @io.IoError {
  let start = self.next_offset
  let n0 = self.segments.length()
  let prev_size = if n0 > 0 { self.segments[n0 - 1].size } else { (0 : Int64) }
  let offsets : Array[UInt64] = []
  let ok = try {
    for rec in records {
      let (key, value, timestamp) = rec
      offsets.push(self.append(key, value, timestamp, do_sync=false))
    }
    true
  } catch {
    _ => false
  }
  if ok {
    match self.sync {
      SyncPolicy::Never => ()
      _ => self.flush()
    }
    offsets
  } else {
    let mut i = n0
    while i < self.segments.length() {
      on_drop(self.segments[i])
      i = i + 1
    }
    let kept : Array[@segment.Segment[W, R]] = []
    let mut j = 0
    while j < n0 {
      kept.push(self.segments[j])
      j = j + 1
    }
    self.segments = kept
    self.index_cache = None
    if n0 > 0 {
      let seg = self.segments[n0 - 1]
      @io.LogTruncate::truncate(seg.writer, prev_size) catch {
        _ => ()
      }
      ignore(seg.rebuild_index() catch { _ => 0 })
      // Truncation is a durable change and must be fsynced like an append.
      seg.fsync_dirty = true
    }
    self.next_offset = start
    ([] : Array[UInt64])
  }
}

///|
/// Locate the segment that owns `offset`, if any. Segments are kept in
/// increasing `base_offset` order, so this binary-searches them.
fn[W, R] Log::find_segment(
  self : Log[W, R],
  offset : UInt64,
) -> @segment.Segment[W, R]? {
  let mut lo = 0
  let mut hi = self.segments.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    let seg = self.segments[mid]
    let base = seg.base_offset
    let end = base + seg.record_count.to_uint64()
    if offset < base {
      hi = mid
    } else if offset >= end {
      lo = mid + 1
    } else {
      return Some(seg)
    }
  }
  None
}

///|
/// Look up a single record by global offset.
pub fn[W, R : @io.LogReader] Log::get(
  self : Log[W, R],
  offset : UInt64,
) -> @core.Record? raise @io.IoError {
  match self.find_segment(offset) {
    Some(seg) => seg.get(offset)
    None => None
  }
}

///|
/// Stream records in `[from, to)` across segments to `f`, without building a
/// full array. Segments that cannot intersect the range are skipped.
pub fn[W, R : @io.LogReader] Log::for_each(
  self : Log[W, R],
  from : UInt64,
  to : UInt64,
  f : (@core.Record) -> Unit,
) -> Unit raise @io.IoError {
  if to <= from {
    return
  }
  for seg in self.segments {
    let base = seg.base_offset
    let seg_end = base + seg.record_count.to_uint64()
    if seg_end > from && base < to {
      seg.for_each(from, to, f)
    }
  }
}

///|
/// Stream records in `[from, to)` across segments to `f` one at a time;
/// returning `false` from `f` stops the whole walk early (later segments are
/// skipped too). Segments that cannot intersect the range are skipped.
pub fn[W, R : @io.LogReader] Log::for_each_while(
  self : Log[W, R],
  from : UInt64,
  to : UInt64,
  f : (@core.Record) -> Bool,
) -> Unit raise @io.IoError {
  if to <= from {
    return
  }
  let mut stop = false
  let n = self.segments.length()
  let mut i = 0
  while i < n && !stop {
    let seg = self.segments[i]
    let base = seg.base_offset
    let seg_end = base + seg.record_count.to_uint64()
    if seg_end > from && base < to {
      seg.for_each_while(from, to, rec => {
        let more = f(rec)
        if !more {
          stop = true
        }
        more
      })
    }
    i = i + 1
  }
}

///|
/// Decode every record in every segment, in append order.
pub fn[W, R : @io.LogReader] Log::scan(
  self : Log[W, R],
) -> Array[@core.Record] raise @io.IoError {
  let out : Array[@core.Record] = []
  for seg in self.segments {
    let recs = seg.scan()
    for rec in recs {
      out.push(rec)
    }
  }
  out
}

///|
/// Decode records whose global offset lies in the half-open range
/// `[from, to)`, skipping segments that cannot intersect the range.
pub fn[W, R : @io.LogReader] Log::scan_range(
  self : Log[W, R],
  from : UInt64,
  to : UInt64,
) -> Array[@core.Record] raise @io.IoError {
  let out : Array[@core.Record] = []
  self.for_each(from, to, rec => out.push(rec))
  out
}

///|
/// Decode records whose global offset lies in the half-open range `[from, to)`,
/// newest first (descending offset).
pub fn[W, R : @io.LogReader] Log::scan_reverse(
  self : Log[W, R],
  from : UInt64,
  to : UInt64,
) -> Array[@core.Record] raise @io.IoError {
  let recs = self.scan_range(from, to)
  let out : Array[@core.Record] = []
  let mut i = recs.length() - 1
  while i >= 0 {
    out.push(recs[i])
    i = i - 1
  }
  out
}

///|
/// The most recent `n` records in append order (oldest of the window first).
/// Returns fewer when the log holds less than `n`; a non-positive `n` yields
/// nothing.
pub fn[W, R : @io.LogReader] Log::tail(
  self : Log[W, R],
  n : Int32,
) -> Array[@core.Record] raise @io.IoError {
  let out : Array[@core.Record] = []
  if n <= 0 {
    return out
  }
  let total = self.next_offset
  let un = n.to_uint64()
  let from = if total > un { total - un } else { (0 : UInt64) }
  self.for_each(from, total, rec => out.push(rec))
  out
}

///|
/// Stream records whose timestamp lies in `[lo, hi)` to `f`, in log (offset)
/// order and including tombstones; returning `false` from `f` stops the walk
/// early. Segments whose persisted time span cannot overlap the range are
/// skipped; a segment without a known span is always scanned.
pub fn[W, R : @io.LogReader] Log::for_each_time_range(
  self : Log[W, R],
  lo : Int64,
  hi : Int64,
  f : (@core.Record) -> Bool,
) -> Unit raise @io.IoError {
  if hi <= lo {
    return
  }
  let mut stop = false
  let n = self.segments.length()
  let mut i = 0
  while i < n && !stop {
    let seg = self.segments[i]
    let overlaps = if seg.has_time_range() {
      seg.max_timestamp() >= lo && seg.min_timestamp() < hi
    } else {
      true
    }
    if overlaps {
      if seg.is_ts_sorted() {
        let from = seg.lower_bound_ts(lo)
        let to = seg.lower_bound_ts(hi)
        if from < to {
          seg.for_each_while(from, to, rec => {
            let more = f(rec)
            if !more {
              stop = true
            }
            more
          })
        }
      } else {
        let end = seg.base_offset + seg.record_count.to_uint64()
        seg.for_each_while(seg.base_offset, end, rec => {
          if rec.timestamp >= lo && rec.timestamp < hi {
            let more = f(rec)
            if !more {
              stop = true
            }
            more
          } else {
            true
          }
        })
      }
    }
    i = i + 1
  }
}

///|
/// Records whose timestamp lies in `[lo, hi)`, in log (offset) order and
/// including tombstones. Segments whose persisted time span cannot overlap the
/// range are skipped; a segment without a known span is always scanned.
pub fn[W, R : @io.LogReader] Log::scan_time_range(
  self : Log[W, R],
  lo : Int64,
  hi : Int64,
) -> Array[@core.Record] raise @io.IoError {
  let out : Array[@core.Record] = []
  self.for_each_time_range(lo, hi, rec => {
    out.push(rec)
    true
  })
  out
}

///|
/// Append a tombstone that marks `key` as deleted, without rewriting history.
pub fn[W : @io.LogWriter, R] Log::delete(
  self : Log[W, R],
  key : Bytes,
  timestamp : Int64,
) -> UInt64 raise @io.IoError {
  self.append(key, b"", timestamp, kind=@core.RecordKind::Delete)
}

///|
/// Append tombstones for many keys with a single fsync at the end — the
/// compliance-purge path erases thousands of keys and must not pay one fsync
/// per tombstone (10k keys: ~17s -> sub-second).
pub fn[W : @io.LogWriter, R] Log::delete_many(
  self : Log[W, R],
  keys : Array[Bytes],
  timestamp : Int64,
) -> Int32 raise @io.IoError {
  for key in keys {
    ignore(
      self.append(
        key,
        b"",
        timestamp,
        kind=@core.RecordKind::Delete,
        do_sync=false,
      ),
    )
  }
  self.flush()
  keys.length()
}

///|
/// Records of `seg` that are still live under the policy at `now`, in log
/// order. Service/level extraction runs only when a differentiated rule can
/// match; a default-only policy uses its day count directly.
fn[W, R : @io.LogReader] collect_live_records(
  seg : @segment.Segment[W, R],
  policy : @core.TtlPolicy,
  now : Int64,
  default_only : Bool,
) -> Array[@core.Record] raise @io.IoError {
  let live : Array[@core.Record] = []
  seg.for_each(seg.base_offset, seg.next_offset, rec => {
    let days = if default_only {
      policy.default_days
    } else {
      let (level, service) = @core.ttl_record_slots(rec.value)
      @core.ttl_days_of(policy, rec.key, level, service)
    }
    // A negative day count means "keep forever" (no matching rule and no
    // default retention); quota-only policies rely on this.
    if days < 0 || rec.timestamp + days * (86400000 : Int64) > now {
      live.push(rec)
    }
  })
  live
}

///|
/// Locally compact one mixed segment: pack its surviving records into a fresh
/// segment starting at the original base offset. Reusing the base keeps every
/// later segment's offsets untouched (the packed run is shorter, so the gap
/// before the next segment stays legal), but offsets *inside* this segment are
/// renumbered. Callers therefore clear consumer cursors and the dedup sidecar
/// when any segment is rewritten. One original segment yields at most one new
/// segment, so a per-level rule that expires every other record does not
/// explode the store into per-record segments.
fn[W : @io.LogWriter, R] Log::rewrite_segment_live(
  self : Log[W, R],
  base : UInt64,
  live : Array[@core.Record],
) -> @segment.Segment[W, R] raise @io.IoError {
  let rebuilt = (self.make)(base)
  for rec in live {
    ignore(rebuilt.append(rec.key, rec.value, rec.timestamp, kind=rec.kind))
  }
  rebuilt
}

///|
/// Differentiated-TTL expiry (3.4): evaluate every record's effective
/// retention days from the policy (the service scope matches the record key
/// or service field, the level scope matches the parsed `level` field; the
/// stricter one wins when both hit, the default otherwise). Fully expired
/// segments are dropped. A mixed segment is locally compacted: its surviving
/// records are packed into one segment at the original base offset, so the
/// expired bytes really leave the disk instead of staying readable until the
/// whole segment ages out and later segments keep their offsets. Offsets
/// inside a rewritten segment are renumbered, so the caller clears consumer
/// cursors and the dedup sidecar when `offsets_renumbered` is true.
/// `next_offset` is preserved; Log::append detects a gap and starts the next
/// segment there. Guarded segments (unread consumer data) are never touched.
/// With `apply=false` (dry-run) nothing is modified and only the plan is
/// counted.
/// Returns (dropped_segments, expired_records_seen, segments_rewritten,
/// offsets_renumbered).
pub fn[W : @io.LogWriter, R : @io.LogReader] Log::expire_by_policy(
  self : Log[W, R],
  now : Int64,
  policy : @core.TtlPolicy,
  apply~ : Bool = true,
  on_drop~ : (@segment.Segment[W, R]) -> Unit,
) -> (Int32, Int32, Int32, Bool) raise @io.IoError {
  let keep : Array[@segment.Segment[W, R]] = []
  let mut dropped : Int32 = 0
  let mut expired_seen : Int32 = 0
  let mut rewritten : Int32 = 0
  let mut renumbered = false
  let mut changed = false
  let n = self.segments.length()
  for i = 0; i < n; i = i + 1 {
    let seg = self.segments[i]
    let default_only = policy.rules.length() == 0 && policy.default_days >= 0
    if seg.record_count == 0 || self.segment_guarded(seg) {
      keep.push(seg)
    } else if default_only && seg.has_time_range() {
      // Default-only retention (the common TTL shape) needs no per-record
      // pass for a whole segment: max_ts proves every record expired, min_ts
      // proves none did. The one boundary segment falls through to the
      // rewrite path so its expired prefix/suffix is physically removed.
      let span = policy.default_days * (86400000 : Int64)
      if seg.max_timestamp() + span <= now {
        dropped = dropped + 1
        expired_seen = expired_seen + seg.record_count
        if apply {
          on_drop(seg)
          changed = true
        } else {
          keep.push(seg)
        }
      } else if seg.min_timestamp() + span > now {
        keep.push(seg)
      } else {
        let live = collect_live_records(seg, policy, now, default_only)
        let seg_expired = seg.record_count - live.length()
        expired_seen = expired_seen + seg_expired
        if seg_expired == 0 {
          keep.push(seg)
        } else if !apply {
          keep.push(seg)
        } else {
          on_drop(seg)
          changed = true
          rewritten = rewritten + 1
          if live.length() == 0 {
            dropped = dropped + 1
          } else {
            keep.push(self.rewrite_segment_live(seg.base_offset, live))
            renumbered = true
          }
        }
      }
    } else {
      let live = collect_live_records(seg, policy, now, default_only)
      let seg_expired = seg.record_count - live.length()
      expired_seen = expired_seen + seg_expired
      if seg_expired == 0 {
        keep.push(seg)
      } else if !apply {
        keep.push(seg)
      } else {
        on_drop(seg)
        changed = true
        rewritten = rewritten + 1
        if live.length() == 0 {
          dropped = dropped + 1
        } else {
          keep.push(self.rewrite_segment_live(seg.base_offset, live))
          renumbered = true
        }
      }
    }
  }
  if apply && changed {
    self.segments = keep
    self.index_cache = None
    // A surviving active run may end before the original next offset (its
    // expired tail was removed). Log::append detects that gap and starts a
    // fresh segment at next_offset, so the offset space stays monotonic.
    if self.partition_ms > 0 && self.segments.length() > 0 {
      let active = self.segments[self.segments.length() - 1]
      match active.get(active.base_offset) {
        Some(rec) =>
          self.active_bucket = time_bucket(rec.timestamp, self.partition_ms)
        None => self.active_bucket = -1
      }
    }
    self.flush()
  } else {
    self.segments = keep
  }
  (dropped, expired_seen, rewritten, renumbered)
}

///|
/// Retention: drop every rolled-over segment that lies entirely before
/// `offset`, invoking `on_drop` (e.g. to delete its backing file) for each.
/// The active (last) segment is never dropped. Returns the number dropped.
pub fn[W, R] Log::drop_before(
  self : Log[W, R],
  offset : UInt64,
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Int32 {
  let keep : Array[@segment.Segment[W, R]] = []
  let mut dropped = 0
  let n = self.segments.length()
  for i = 0; i < n; i = i + 1 {
    let seg = self.segments[i]
    let seg_end = seg.base_offset + seg.record_count.to_uint64()
    if i < n - 1 && seg_end <= offset && !self.segment_guarded(seg) {
      on_drop(seg)
      dropped = dropped + 1
    } else {
      keep.push(seg)
    }
  }
  self.segments = keep
  self.index_cache = None
  dropped
}

///|
/// Retention: keep only the newest `keep` segments, dropping older ones via
/// `on_drop`. Returns the number dropped.
pub fn[W, R] Log::retain_last(
  self : Log[W, R],
  keep : Int32,
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Int32 {
  let n = self.segments.length()
  let effective = if keep < 1 { 1 } else { keep }
  let drop_count = if n > effective { n - effective } else { 0 }
  let kept : Array[@segment.Segment[W, R]] = []
  let mut dropped = 0
  for i = 0; i < n; i = i + 1 {
    if i < drop_count && !self.segment_guarded(self.segments[i]) {
      on_drop(self.segments[i])
      dropped = dropped + 1
    } else {
      kept.push(self.segments[i])
    }
  }
  self.segments = kept
  self.index_cache = None
  dropped
}

///|
/// Retention by total bytes: drop the oldest rolled-over segments until the
/// remaining bytes are at most `max_bytes`. The active segment is never
/// dropped. Returns the number dropped.
pub fn[W, R] Log::retain_max_bytes(
  self : Log[W, R],
  max_bytes : Int64,
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Int32 {
  let n = self.segments.length()
  let mut total : Int64 = 0
  for seg in self.segments {
    total = total + seg.size
  }
  let kept : Array[@segment.Segment[W, R]] = []
  let mut dropped = 0
  for i = 0; i < n; i = i + 1 {
    let seg = self.segments[i]
    if i < n - 1 && total > max_bytes && !self.segment_guarded(seg) {
      on_drop(seg)
      total = total - seg.size
      dropped = dropped + 1
    } else {
      kept.push(seg)
    }
  }
  self.segments = kept
  self.index_cache = None
  dropped
}

///|
/// Whether every record in `seg` has been superseded by a later record for the
/// same key (a newer put, or a tombstone), so dropping the segment loses no
/// live data.
fn[W, R : @io.LogReader] segment_all_superseded(
  seg : @segment.Segment[W, R],
  index : KeyIndex,
) -> Bool raise @io.IoError {
  let end = seg.base_offset + seg.record_count.to_uint64()
  let mut all = true
  seg.for_each(seg.base_offset, end, rec => {
    if rec.is_delete() {
      // Dropping a tombstone could resurrect an older put that lives in a
      // surviving segment, so segments carrying tombstones are kept.
      all = false
    } else {
      match index.latest(rec.key) {
        Some(off) => if off <= rec.offset { all = false }
        None => ()
      }
    }
  })
  all
}

///|
/// Drop rolled-over segments every record of which has been superseded by a
/// later record for the same key, so removing them loses no live data. The
/// active (last) segment is never dropped. Returns the number dropped.
pub fn[W, R : @io.LogReader] Log::prune_superseded(
  self : Log[W, R],
  index : KeyIndex,
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Int32 raise @io.IoError {
  let kept : Array[@segment.Segment[W, R]] = []
  let mut dropped = 0
  let n = self.segments.length()
  let mut i = 0
  while i < n {
    let seg = self.segments[i]
    if i < n - 1 &&
      !self.segment_guarded(seg) &&
      segment_all_superseded(seg, index) {
      on_drop(seg)
      dropped = dropped + 1
    } else {
      kept.push(seg)
    }
    i = i + 1
  }
  self.segments = kept
  self.index_cache = None
  dropped
}

///|
/// Number of rolled-over segments that `prune_superseded` would drop.
pub fn[W, R : @io.LogReader] Log::count_superseded(
  self : Log[W, R],
  index : KeyIndex,
) -> Int32 raise @io.IoError {
  let n = self.segments.length()
  let mut count = 0
  let mut i = 0
  while i < n {
    if i < n - 1 && segment_all_superseded(self.segments[i], index) {
      count = count + 1
    }
    i = i + 1
  }
  count
}

///|
/// Merge the two oldest segments whenever they are offset-contiguous, repeating
/// until the log holds at most `max_segments` segments or no contiguous pair
/// remains. Logical offsets are preserved (the combined segment starts at the
/// first segment's base). The older segments are handed to `on_drop`. Returns
/// the number of merges performed.
pub fn[W : @io.LogWriter, R : @io.LogReader] Log::merge_segments(
  self : Log[W, R],
  max_segments : Int32,
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Int32 raise @io.IoError {
  let mut merged = 0
  while self.segments.length() >= 2 && self.segments.length() > max_segments {
    let a = self.segments[0]
    let b = self.segments[1]
    if b.base_offset != a.base_offset + a.record_count.to_uint64() {
      break
    }
    let ra = a.scan() catch { _ => break }
    let rb = b.scan() catch { _ => break }
    on_drop(a)
    on_drop(b)
    let combined = (self.make)(a.base_offset)
    if combined.byte_size() > (0 : Int64) {
      raise @io.IoError::Corrupt((0 : Int64))
    }
    for rec in ra {
      ignore(combined.append(rec.key, rec.value, rec.timestamp, kind=rec.kind))
    }
    for rec in rb {
      ignore(combined.append(rec.key, rec.value, rec.timestamp, kind=rec.kind))
    }
    let rebuilt : Array[@segment.Segment[W, R]] = [combined]
    let mut i = 2
    while i < self.segments.length() {
      rebuilt.push(self.segments[i])
      i = i + 1
    }
    self.segments = rebuilt
    self.index_cache = None
    merged = merged + 1
  }
  // The rewritten segment bypasses SyncPolicy (it replays via Segment::append),
  // and the old files are already gone — fsync it before returning.
  self.flush()
  merged
}

///|
/// Retention by timestamp: drop every rolled-over segment whose last record is
/// older than `cutoff`, invoking `on_drop` for each. Assumes timestamps are
/// non-decreasing across the log (the usual append-only event ordering); the
/// active (last) segment is never dropped. Returns the number dropped.
pub fn[W, R : @io.LogReader] Log::retain_before(
  self : Log[W, R],
  cutoff : Int64,
  on_drop : (@segment.Segment[W, R]) -> Unit,
) -> Int32 raise @io.IoError {
  let kept : Array[@segment.Segment[W, R]] = []
  let mut dropped = 0
  let n = self.segments.length()
  for i = 0; i < n; i = i + 1 {
    let seg = self.segments[i]
    let expired = if seg.record_count > 0 {
      let last = seg.base_offset + (seg.record_count - 1).to_uint64()
      match seg.get(last) {
        Some(rec) => rec.timestamp < cutoff
        None => false
      }
    } else {
      true
    }
    if i < n - 1 && expired && !self.segment_guarded(seg) {
      on_drop(seg)
      dropped = dropped + 1
    } else {
      kept.push(seg)
    }
  }
  self.segments = kept
  self.index_cache = None
  dropped
}

///|
/// Result of a full-log integrity sweep.
pub(all) struct VerifyReport {
  segments : Int32
  records : Int32
  first_bad_offset : UInt64?
  first_bad_checksum : UInt64?
}

///|
/// Fast integrity check that decodes no record bodies: verifies segment
/// contiguity, per-segment counter consistency, and the stored whole-segment
/// CRC32 where available. Much cheaper than `verify` on large directories, but
/// it cannot detect corruption inside individual records that have no recorded
/// segment checksum. The report shape matches `verify`.
pub fn[W, R : @io.LogReader] Log::verify_fast(self : Log[W, R]) -> VerifyReport {
  let mut expected : UInt64 = 0
  let mut records : Int32 = 0
  let mut bad_found = false
  let mut bad_at : UInt64 = 0
  let mut bad_ck_found = false
  let mut bad_ck_at : UInt64 = 0
  for seg in self.segments {
    if !bad_found && seg.base_offset < expected {
      bad_found = true
      bad_at = expected
    }
    if seg.has_checksum() {
      let stored = seg.stored_checksum()
      let actual = Some(seg.compute_checksum()) catch { _ => None }
      match actual {
        Some(a) =>
          if a != stored && !bad_ck_found {
            bad_ck_found = true
            bad_ck_at = seg.base_offset
          }
        None =>
          if !bad_ck_found {
            bad_ck_found = true
            bad_ck_at = seg.base_offset
          }
      }
    }
    let count = seg.record_count
    if !bad_found && seg.base_offset + count.to_uint64() != seg.next_offset {
      bad_found = true
      bad_at = seg.next_offset
    }
    expected = seg.next_offset
    records = records + count
  }
  {
    segments: self.segments.length(),
    records,
    first_bad_offset: if bad_found {
      Some(bad_at)
    } else {
      None
    },
    first_bad_checksum: if bad_ck_found {
      Some(bad_ck_at)
    } else {
      None
    },
  }
}

///|
/// Sweep the whole log in order, checking that segments are ordered and
/// non-overlapping (holes left by retention/pruning are legal), that every
/// record decodes, and that offsets run contiguously inside each segment. The
/// first inconsistency is reported via `first_bad_offset`; a healthy log
/// leaves it empty.
pub fn[W, R : @io.LogReader] Log::verify(self : Log[W, R]) -> VerifyReport {
  let mut expected : UInt64 = 0
  let mut records : Int32 = 0
  let mut bad_found = false
  let mut bad_at : UInt64 = 0
  let mut bad_ck_found = false
  let mut bad_ck_at : UInt64 = 0
  for seg in self.segments {
    if !bad_found && seg.base_offset < expected {
      bad_found = true
      bad_at = expected
    }
    if seg.has_checksum() {
      let stored = seg.stored_checksum()
      let actual = Some(seg.compute_checksum()) catch { _ => None }
      match actual {
        Some(a) =>
          if a != stored && !bad_ck_found {
            bad_ck_found = true
            bad_ck_at = seg.base_offset
          }
        None =>
          if !bad_ck_found {
            bad_ck_found = true
            bad_ck_at = seg.base_offset
          }
      }
    }
    let recs = seg.scan() catch {
      _ => {
        if !bad_found {
          bad_found = true
          bad_at = expected
        }
        []
      }
    }
    let mut rel : UInt64 = seg.base_offset
    for rec in recs {
      if !bad_found && rec.offset != rel {
        bad_found = true
        bad_at = rel
      }
      rel = rel + (1 : UInt64)
      records = records + 1
    }
    expected = seg.base_offset + seg.record_count.to_uint64()
  }
  {
    segments: self.segments.length(),
    records,
    first_bad_offset: if bad_found {
      Some(bad_at)
    } else {
      None
    },
    first_bad_checksum: if bad_ck_found {
      Some(bad_ck_at)
    } else {
      None
    },
  }
}

///|
/// Serialize every record (including tombstones) as a stream of self-checking
/// record frames. The result can be persisted and later replayed with
/// `import_bytes` into another log directory.
pub fn[W, R : @io.LogReader] Log::export_bytes(
  self : Log[W, R],
) -> Bytes raise @io.IoError {
  let buf = @buffer.Buffer::Buffer()
  self.for_each((0 : UInt64), self.next_offset, rec => {
    buf.write_bytesview(rec.encode())
  })
  buf.to_bytes()
}

///|
/// Replay a record stream produced by `export_bytes`, appending each record
/// (put or tombstone) in order. Returns the number of records imported. A
/// truncated or corrupt frame aborts with `IoError::Corrupt`.
pub fn[W : @io.LogWriter, R] Log::import_bytes(
  self : Log[W, R],
  data : Bytes,
) -> Int32 raise @io.IoError {
  let total = data.length()
  let mut pos : Int32 = 0
  let mut n : Int32 = 0
  while pos < total {
    let (rec, next) = @core.decode_record(data, pos) catch {
      _ => raise @io.IoError::Corrupt(pos.to_int64())
    }
    ignore(self.append(rec.key, rec.value, rec.timestamp, kind=rec.kind))
    pos = next
    n = n + 1
  }
  if self.sync is SyncPolicy::Batch {
    self.flush()
  }
  n
}

///|
/// A read-only summary of one segment, for observability. `bytes` is the
/// logical (uncompressed) record size; `disk_bytes` is what the segment
/// occupies on disk (equal to `bytes` unless compressed).
pub(all) struct SegmentSummary {
  base_offset : UInt64
  records : Int32
  bytes : Int64
  disk_bytes : Int64
  compressed : Bool
  has_span : Bool
  min_ts : Int64
  max_ts : Int64
}

///|
/// Summarize every segment (counts, sizes, compression and time span) without
/// decoding record bodies.
pub fn[W, R : @io.LogReader] Log::segment_summaries(
  self : Log[W, R],
) -> Array[SegmentSummary] {
  let out : Array[SegmentSummary] = []
  for seg in self.segments {
    out.push({
      base_offset: seg.base_offset,
      records: seg.count(),
      bytes: seg.byte_size(),
      disk_bytes: seg.reader.length(),
      compressed: seg.is_compressed(),
      has_span: seg.has_time_range(),
      min_ts: seg.min_timestamp(),
      max_ts: seg.max_timestamp(),
    })
  }
  out
}
