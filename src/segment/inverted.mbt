///|
/// Inverted index over one segment (3.2): a term→record-index posting list
/// (word-level full-text over ASCII tokens, lowercased) plus a field-column
/// posting list keyed by the exact `name=value` pair (and `__key__=<key>`
/// for the record key) for high-frequency filter fields. Built lazily from
/// the segment data and persisted as the `<base>.log.inv` sidecar; the linear
/// scans remain the fallback whenever the index is absent.
pub(all) struct InvIndex {
  terms : @hashmap.HashMap[Bytes, Array[Int32]]
  fields : @hashmap.HashMap[Bytes, Array[Int32]]
  // Lazily sorted term keys for prefix lookups (3.6→4.1 third round): built
  // on first use, not persisted — the sidecar layout is unchanged.
  mut sorted_terms : Array[Bytes]
}

///|
const INV_MAGIC : UInt32 = 0x4D4C4956

///|
const INV_VERSION : UInt32 = 8

///|
const INV_HEADER : Int32 = 12

///|
/// Upper bound on one posting list (per segment) so a pathological value
/// cannot blow up memory or the sidecar.
const INV_MAX_POSTINGS : Int32 = 1_000_000

///|
/// Split bytes into word tokens: maximal runs of ASCII letters/digits with
/// A-Z folded to a-z; tokens of 1..32 bytes are kept. This is a word-level
/// (not substring) index — CJK and other non-ASCII text yields no tokens and
/// should use the linear `search` instead. At most `max_terms` tokens are
/// produced.
pub fn tokenize(b : Bytes, max_terms : Int32) -> Array[Bytes] {
  let out : Array[Bytes] = []
  let mut cur = @buffer.Buffer::Buffer()
  let n = b.length()
  let mut i = 0
  while i < n {
    let c = b.at(i).to_int()
    let is_word = (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122)
    if is_word {
      if c >= 65 && c <= 90 {
        cur.write_byte((c + 32).to_byte())
      } else {
        cur.write_byte(b.at(i))
      }
    } else {
      let tok = cur.to_bytes()
      cur = @buffer.Buffer::Buffer()
      if tok.length() >= 1 && tok.length() <= 32 && out.length() < max_terms {
        out.push(tok)
      }
      if c >= 128 {
        // Non-ASCII (CJK etc.): index each UTF-8 character as a unigram token
        // so Chinese queries hit the inverted index without a dictionary.
        let mut clen = 1
        if c >= 240 {
          clen = 4
        } else if c >= 224 {
          clen = 3
        } else if c >= 192 {
          clen = 2
        }
        let end = if i + clen <= n { i + clen } else { n }
        let mut ok = true
        let mut k = i + 1
        while k < end {
          let cc = b.at(k).to_int()
          if cc < 128 || cc > 191 {
            ok = false
            break
          }
          k = k + 1
        }
        if ok && end - i <= 32 && out.length() < max_terms {
          out.push(@core.slice(b, i, end))
        }
        i = end - 1
      }
    }
    i = i + 1
  }
  let tail = cur.to_bytes()
  if tail.length() >= 1 && tail.length() <= 32 && out.length() < max_terms {
    out.push(tail)
  }
  out
}

///|
fn inv_add(
  map : @hashmap.HashMap[Bytes, Array[Int32]],
  key : Bytes,
  idx : Int32,
) -> Unit {
  match map.get(key) {
    Some(arr) => if arr.length() < INV_MAX_POSTINGS { arr.push(idx) }
    None => map.set(key, [idx])
  }
}

///|
/// ASCII lowercase copy (field-column values are probed case-insensitively
/// by the pushdown, so alias-shaped records must be stored folded).
fn inv_lower_bytes(b : Bytes) -> Bytes {
  let out = @buffer.Buffer::Buffer()
  let n = b.length()
  let mut i = 0
  while i < n {
    let c = b.at(i).to_int()
    if c >= 65 && c <= 90 {
      out.write_byte((c + 32).to_byte())
    } else {
      out.write_byte(b.at(i))
    }
    i = i + 1
  }
  out.to_bytes()
}

///|
/// Add one `name=value` field-column entry, normalizing through the unified
/// schema (2.2): the field name is squashed to its canonical slot name
/// (`severity_text` → `level`, `service.name` → `service`) and the value is
/// ASCII-lowercased for the five non-ts slots. Query-side pushdown probes
/// exactly those canonical names with lowercase values — without this,
/// alias-shaped KV records and SDK-style JSON records miss the columns and
/// `query --indexed` would skip whole segments containing matches (false
/// negatives). Non-canonical fields keep their literal name/value.
fn inv_add_field(
  fields : @hashmap.HashMap[Bytes, Array[Int32]],
  name : Bytes,
  value : Bytes,
  idx : Int32,
) -> Unit {
  let slot = @core.canonical_field(name)
  let (nb, vb) = if slot == 1 {
    // Match schema_from_fields: a numeric spelling on its own scale becomes the
    // level word (severity_number 1-24 = OTel, other level fields = log4j
    // decades). Without this `--indexed --level error` skipped a `level=40`
    // segment while the plain query matched it.
    let word = match @core.level_word_for_field(name, value) {
      Some(w) => w
      None => inv_lower_bytes(value)
    }
    (b"level", word)
  } else if slot == 2 {
    (b"service", inv_lower_bytes(value))
  } else if slot == 3 {
    (b"host", inv_lower_bytes(value))
  } else if slot == 4 {
    (b"trace_id", inv_lower_bytes(value))
  } else if slot == 5 {
    (b"message", inv_lower_bytes(value))
  } else {
    // Non-canonical VALUES keep their literal spelling (base64/hex/paths
    // carry case-sensitive semantics, and the query side probes both
    // spellings — M195). The NAME however folds: the column name is a probe
    // target and the linear refinement matches names case-insensitively, so
    // a record's `Latency=250` must be findable as `--where latency=250` —
    // a literal-case column name made the pushdown probe miss its own match
    // (the query side cannot enumerate the record side's spellings).
    (inv_lower_bytes(name), value)
  }
  let fb = @buffer.Buffer::Buffer()
  fb.write_bytesview(nb)
  fb.write_bytesview(b"=")
  fb.write_bytesview(vb)
  inv_add(fields, fb.to_bytes(), idx)
  // A PRIORITY pair (syslog/journald, deliberately outside the canonical
  // slot map because its 0-7 scale collides with the OTel 1-24 rank) carries
  // level evidence the linear schema extraction consumes as a last resort —
  // so the field column must hold the same level word, or `--level` /
  // `--level-min` pushdowns would skip the segment while a plain query still
  // matched the record (4.2 fourth round). The literal priority column stays
  // for `--where priority=N`. The name is matched case-insensitively (the
  // column itself folds the name, so `nb == name` no longer holds for
  // upper-case spellings) and the word must be a real 0-7 value (the helper
  // rejects everything else).
  if inv_lower_bytes(name) == b"priority" {
    match @core.level_word_from_syslog(value) {
      Some(word) => {
        let lb = @buffer.Buffer::Buffer()
        lb.write_bytesview(b"level=")
        lb.write_bytesview(word)
        inv_add(fields, lb.to_bytes(), idx)
      }
      None => ()
    }
  }
}

///|
/// Build (or rebuild) the inverted + field-column index by streaming every
/// record once: the key and the value are tokenized into terms; the exact
/// `name=value` pairs of the value plus `__key__=<key>` go into the field
/// columns. Postings stay in record-index order (ascending offsets).
pub fn[W, R : @io.LogReader] Segment::build_inv_index(
  self : Segment[W, R],
) -> Unit raise @io.IoError {
  let terms : @hashmap.HashMap[Bytes, Array[Int32]] = @hashmap.HashMap::HashMap([],
  )
  let fields : @hashmap.HashMap[Bytes, Array[Int32]] = @hashmap.HashMap::HashMap([],
  )
  let mut counter : Int32 = 0
  self.for_each(self.base_offset, self.next_offset, rec => {
    let idx = counter
    counter = counter + 1
    for tok in tokenize(rec.key, 16) {
      inv_add(terms, tok, idx)
    }
    for tok in tokenize(rec.value, 64) {
      inv_add(terms, tok, idx)
    }
    // The field columns must use the same extraction contract as the query
    // filter (3.2 fifth round): `@core.value_fields` flattens JSON bodies
    // AND container-wrapped records (`2026-... stdout F {...}` — the
    // CRI/Docker shape used to leave empty columns here, so `query --indexed`
    // skipped the segment even when it held matches) and merges trailing
    // `--meta` kv pairs.
    for pair in @core.value_fields(rec.value) {
      inv_add_field(fields, pair.0, pair.1, idx)
    }
    let kb = @buffer.Buffer::Buffer()
    kb.write_bytesview(b"__key__=")
    kb.write_bytesview(rec.key)
    inv_add(fields, kb.to_bytes(), idx)
  })
  self.inv_index = Some({ terms, fields, sorted_terms: [], })
  self.inv_mode = 0
}

///|
/// Lazily build the index when absent.
pub fn[W, R : @io.LogReader] Segment::ensure_inv_index(
  self : Segment[W, R],
) -> Unit raise @io.IoError {
  match self.inv_index {
    // A fields-only/terms-only sidecar load is a half index: a caller that
    // asks for the full index rebuilds it rather than silently missing one
    // table.
    Some(_) => if self.inv_mode != 0 { self.build_inv_index() }
    None => self.build_inv_index()
  }
}

///|
/// Posting list of a term (record indices within the segment); empty when
/// the index is not built or the term is absent.
pub fn[W, R] Segment::inv_term_postings(
  self : Segment[W, R],
  term : Bytes,
) -> Array[Int32] {
  match self.inv_index {
    Some(ix) =>
      match ix.terms.get(term) {
        Some(arr) => arr
        None => []
      }
    None => []
  }
}

///|
/// Posting list of an exact `name=value` (or `__key__=<key>`) column; empty
/// when the index is not built or the pair is absent.
pub fn[W, R] Segment::inv_field_postings(
  self : Segment[W, R],
  name : Bytes,
  value : Bytes,
) -> Array[Int32] {
  match self.inv_index {
    Some(ix) => {
      let fb = @buffer.Buffer::Buffer()
      fb.write_bytesview(name)
      fb.write_bytesview(b"=")
      fb.write_bytesview(value)
      match ix.fields.get(fb.to_bytes()) {
        Some(arr) => arr
        None => []
      }
    }
    None => []
  }
}

///|
/// Union of the posting lists of every token that starts with `term`
/// (ascending, deduplicated). Powers `--inverted` substring semantics: the
/// exact-token posting alone misses records whose value contains the query
/// only as a prefix of a longer token (`payment` vs `payments`), which made
/// the inverted path disagree with the linear substring search. The sorted
/// key cache is built once per index instance.
pub fn[W, R] Segment::inv_term_prefix_postings(
  self : Segment[W, R],
  term : Bytes,
) -> Array[Int32] {
  match self.inv_index {
    Some(ix) => {
      if ix.sorted_terms.length() == 0 && ix.terms.length() > 0 {
        let keys : Array[Bytes] = []
        ix.terms.each(fn(k, _) { keys.push(k) })
        keys
        .mut_view()
        .sort_by(fn(a, b) {
          let d = a.lexical_compare(b)
          if d < 0 {
            -1
          } else if d > 0 {
            1
          } else {
            0
          }
        })
        ix.sorted_terms = keys
      }
      // Binary search the first key >= term, then collect keys while they
      // extend `term`.
      let mut lo = 0
      let mut hi = ix.sorted_terms.length()
      while lo < hi {
        let mid = (lo + hi) / 2
        let d = ix.sorted_terms[mid].lexical_compare(term)
        if d < 0 {
          lo = mid + 1
        } else {
          hi = mid
        }
      }
      let seen : @hashmap.HashMap[UInt64, Bool] = @hashmap.HashMap::HashMap([])
      let out : Array[Int32] = []
      let mut i = lo
      while i < ix.sorted_terms.length() {
        let k = ix.sorted_terms[i]
        if k.length() < term.length() {
          break
        }
        let mut is_prefix = true
        let mut j = 0
        while j < term.length() {
          if k.at(j) != term.at(j) {
            is_prefix = false
            j = term.length()
          }
          j = j + 1
        }
        if !is_prefix {
          break
        }
        match ix.terms.get(k) {
          Some(arr) =>
            for idx in arr {
              let u = idx.to_uint64()
              if seen.get(u) is None {
                seen.set(u, true)
                out.push(idx)
              }
            }
          None => ()
        }
        i = i + 1
      }
      out
      .mut_view()
      .sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
      out
    }
    None => []
  }
}

///|
/// Intersection of the prefix posting lists for every query token (4.1): a
/// record that contains the requested word/phrase/substring must contain all
/// of its tokens, so counting token hits and keeping records with the full
/// count yields a superset for the caller's substring refinement. Intersection
/// matters for CJK: `数据库` tokenizes to 数/据/库 and a union would select
/// every record sharing even one common character; a phrase like `user login`
/// gets the same narrowing. Each list is already ascending and deduplicated,
/// so the result is sorted. Returns empty when any token has no posting (the
/// caller then falls back to a linear scan).
pub fn[W, R] Segment::inv_tokens_intersection_postings(
  self : Segment[W, R],
  terms : Array[Bytes],
) -> Array[Int32] {
  if terms.length() == 0 {
    return []
  }
  let counts : @hashmap.HashMap[Int32, Int32] = @hashmap.HashMap::HashMap([])
  for term in terms {
    for idx in self.inv_term_prefix_postings(term) {
      counts.set(
        idx,
        match counts.get(idx) {
          Some(c) => c + 1
          None => 1
        },
      )
    }
  }
  let out : Array[Int32] = []
  counts.each(fn(idx, c) { if c == terms.length() { out.push(idx) } })
  out
  .mut_view()
  .sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
  out
}

///|
/// Intersection of all structured filter postings for one segment (4.2): each
/// filter is a union over its name/value case variants (and the `__key__`
/// column for service), and a record must appear in every filter's union. This
/// is the storage-layer execution of the combined AND: the caller only refines
/// the returned candidates, instead of fetching the shortest list and
/// rechecking every other condition per record. An empty result means the
/// segment cannot match (no posting for one condition, or no common record).
pub fn[W, R] Segment::inv_fields_intersection_postings(
  self : Segment[W, R],
  filters : Array[(Array[Bytes], Array[Bytes], Bool)],
) -> Array[Int32] {
  if filters.length() == 0 {
    return []
  }
  let counts : @hashmap.HashMap[Int32, Int32] = @hashmap.HashMap::HashMap([])
  for f in filters {
    let (names, vals, also_key) = f
    let set : @hashmap.HashMap[Int32, Bool] = @hashmap.HashMap::HashMap([])
    for name in names {
      for v in vals {
        for i in self.inv_field_postings(name, v) {
          set.set(i, true)
        }
      }
    }
    if also_key {
      for v in vals {
        for i in self.inv_field_postings(b"__key__", v) {
          set.set(i, true)
        }
      }
    }
    if set.length() == 0 {
      return []
    }
    set.each(fn(i, _) {
      counts.set(
        i,
        match counts.get(i) {
          Some(c) => c + 1
          None => 1
        },
      )
    })
  }
  let out : Array[Int32] = []
  counts.each(fn(i, c) { if c == filters.length() { out.push(i) } })
  out
  .mut_view()
  .sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
  out
}

///|
/// Write a LEB128 varint (3.3 columnar compression): postings are stored as
/// deltas of the strictly increasing record indices, so most deltas fit in
/// one byte instead of a fixed 4-byte word.
fn inv_write_varint(buf : @buffer.Buffer, v : Int32) -> Unit {
  let mut x = v.reinterpret_as_uint()
  while x >= (0x80 : UInt32) {
    buf.write_byte(
      ((x & (0x7F : UInt32)) | (0x80 : UInt32)).reinterpret_as_int().to_byte(),
    )
    x = x >> 7
  }
  buf.write_byte(x.reinterpret_as_int().to_byte())
}

///|
/// Read a LEB128 varint written by `inv_write_varint`; `Truncated` when the
/// bytes run past `end` or the value exceeds 5 bytes.
fn inv_read_varint(
  data : Bytes,
  pos : Int32,
  end : Int32,
) -> (Int32, Int32) raise @core.MetaError {
  let mut x : UInt32 = 0
  let mut shift : Int32 = 0
  let mut p = pos
  let mut go = true
  while go {
    if p >= end {
      raise @core.MetaError::Truncated(p)
    }
    let b = data.at(p).to_int()
    x = x | ((b & 0x7F).reinterpret_as_uint() << shift)
    p = p + 1
    if b < 0x80 {
      go = false
    } else {
      shift = shift + 7
      if shift > 28 {
        raise @core.MetaError::Truncated(p)
      }
    }
  }
  (x.reinterpret_as_int(), p)
}

///|
/// Lexicographic byte compare for front-coded key ordering.
fn inv_bytes_compare(a : Bytes, b : Bytes) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n {
    let ca = a.at(i).to_int()
    let cb = b.at(i).to_int()
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
    i = i + 1
  }
  if a.length() < b.length() {
    -1
  } else if a.length() > b.length() {
    1
  } else {
    0
  }
}

///|
fn inv_shared_prefix(a : Bytes, b : Bytes) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n && a.at(i).to_int() == b.at(i).to_int() {
    i = i + 1
  }
  i
}

///|
fn inv_encode_table(
  body : @buffer.Buffer,
  map : @hashmap.HashMap[Bytes, Array[Int32]],
) -> Unit {
  // Front coding (3.3 v3): entries are written in lexicographic key order and
  // each key stores only its shared-prefix length plus the remaining suffix.
  // Field columns like `trace_id=t12345` share long prefixes across entries,
  // and terms like `evt-123` / `t123` share one as well, so this shrinks the
  // sidecar noticeably versus repeating every key in full.
  let entries : Array[(Bytes, Array[Int32])] = []
  map.each(fn(k, arr) { entries.push((k, arr)) })
  entries.mut_view().sort_by(fn(a, b) { inv_bytes_compare(a.0, b.0) })
  body.write_uint_le(entries.length().reinterpret_as_uint())
  let mut prev : Bytes = b""
  for entry in entries {
    let k = entry.0
    let shared = inv_shared_prefix(prev, k)
    inv_write_varint(body, shared)
    let suffix = @core.slice(k, shared, k.length())
    inv_write_varint(body, suffix.length())
    body.write_bytesview(suffix)
    let arr = entry.1
    inv_write_varint(body, arr.length())
    let mut last : Int32 = 0
    for idx in arr {
      inv_write_varint(body, idx - last)
      last = idx
    }
    prev = k
  }
}

///|
/// Serialize for the `<base>.log.inv` sidecar: magic, version, the term
/// table, the field table, then a CRC32 over everything before it.
pub fn InvIndex::encode(self : InvIndex) -> Bytes {
  let body = @buffer.Buffer::Buffer()
  body.write_uint_le(INV_MAGIC)
  body.write_uint_le(INV_VERSION)
  inv_encode_table(body, self.terms)
  inv_encode_table(body, self.fields)
  let bytes = body.to_bytes()
  let out = @buffer.Buffer::Buffer()
  out.write_bytesview(bytes)
  out.write_uint_le(@core.crc32(bytes))
  out.to_bytes()
}

///|
fn inv_decode_table(
  data : Bytes,
  pos : Int32,
  body_end : Int32,
) -> (Int32, @hashmap.HashMap[Bytes, Array[Int32]]) raise @core.MetaError {
  let map : @hashmap.HashMap[Bytes, Array[Int32]] = @hashmap.HashMap::HashMap([])
  let count = meta_u32(data, pos).reinterpret_as_int()
  if count < 0 {
    raise @core.MetaError::Truncated(pos)
  }
  let mut p = pos + 4
  let mut prev : Bytes = b""
  let mut i = 0
  while i < count {
    // Entry layout (matching inv_encode_table v3): shared prefix length,
    // suffix length, suffix bytes, posting count, postings as varint deltas.
    let (shared, p1) = inv_read_varint(data, p, body_end)
    if shared < 0 || shared > prev.length() {
      raise @core.MetaError::Truncated(p1)
    }
    let (slen, p2) = inv_read_varint(data, p1, body_end)
    if p2 > body_end || slen < 0 || slen > body_end - p2 {
      raise @core.MetaError::Truncated(p2)
    }
    let suffix = @core.slice(data, p2, p2 + slen)
    // Rebuild the front-coded key in one exactly-sized array (no Buffer
    // growth); the zero-copy Bytes view becomes the hashmap key.
    let key_bytes = FixedArray::make(shared + slen, b'\x00')
    if shared > 0 {
      key_bytes.blit_from_bytes(0, prev, 0, shared)
    }
    key_bytes.blit_from_bytes(shared, suffix, 0, slen)
    let key = key_bytes.unsafe_reinterpret_as_bytes()
    let p3 = p2 + slen
    let (n, p4) = inv_read_varint(data, p3, body_end)
    if n < 0 || n > INV_MAX_POSTINGS {
      raise @core.MetaError::Truncated(p4)
    }
    let arr : Array[Int32] = []
    let mut cur : Int32 = 0
    let mut dp = p4
    let mut j = 0
    while j < n {
      let (d, np) = inv_read_varint(data, dp, body_end)
      cur = cur + d
      arr.push(cur)
      dp = np
      j = j + 1
    }
    map.set(key, arr)
    prev = key
    p = dp
    i = i + 1
  }
  (p, map)
}

///|
/// Validate sidecar magic/version/CRC and return the body end.
fn inv_validate(data : Bytes) -> Int32 raise @core.MetaError {
  let total = data.length()
  if total < INV_HEADER + 4 {
    raise @core.MetaError::Truncated(total)
  }
  if meta_u32(data, 0) != INV_MAGIC {
    raise @core.MetaError::BadMagic
  }
  let version = meta_u32(data, 4)
  // Exact version: v1 had uncompressed postings, silently reading it as v2
  // would yield garbage — reject and let the caller rebuild instead.
  if version != INV_VERSION {
    raise @core.MetaError::BadVersion(version)
  }
  let body_end = total - 4
  let expected = meta_u32(data, body_end)
  let actual = @core.crc32_range(data, 0, body_end)
  if expected != actual {
    raise @core.MetaError::BadCrc(expected, actual)
  }
  body_end
}

///|
/// Advance past a front-coded table without building keys or postings. Field
/// queries only need the second table; skipping the term table this way avoids
/// allocating hundreds of thousands of term keys per query (3.2: a 200k-record
/// store spent ~700ms just materializing term maps before filtering fields).
fn inv_skip_table(
  data : Bytes,
  pos : Int32,
  body_end : Int32,
) -> Int32 raise @core.MetaError {
  let count = meta_u32(data, pos).reinterpret_as_int()
  if count < 0 {
    raise @core.MetaError::Truncated(pos)
  }
  let mut p = pos + 4
  let mut prev_len : Int32 = 0
  let mut i = 0
  while i < count {
    let (shared, p1) = inv_read_varint(data, p, body_end)
    if shared < 0 || shared > prev_len {
      raise @core.MetaError::Truncated(p1)
    }
    let (slen, p2) = inv_read_varint(data, p1, body_end)
    if p2 > body_end || slen < 0 || slen > body_end - p2 {
      raise @core.MetaError::Truncated(p2)
    }
    let p3 = p2 + slen
    let (n, p4) = inv_read_varint(data, p3, body_end)
    if n < 0 || n > INV_MAX_POSTINGS {
      raise @core.MetaError::Truncated(p4)
    }
    let mut dp = p4
    let mut j = 0
    while j < n {
      let (_, np) = inv_read_varint(data, dp, body_end)
      dp = np
      j = j + 1
    }
    prev_len = shared + slen
    p = dp
    i = i + 1
  }
  p
}

///|
/// Parse a sidecar produced by `encode`, validating magic, version and CRC.
pub fn decode_inv_index(data : Bytes) -> InvIndex raise @core.MetaError {
  let body_end = inv_validate(data)
  let (p1, terms) = inv_decode_table(data, 8, body_end)
  let (p2, fields) = inv_decode_table(data, p1, body_end)
  if p2 != body_end {
    raise @core.MetaError::Truncated(p2)
  }
  { terms, fields, sorted_terms: [], }
}

///|
/// Decode only the field-column table (query `--indexed`): the term table is
/// skipped without allocating keys or postings. The caller marks the segment
/// fields-only so a later term lookup reloads the other half.
pub fn decode_inv_fields(data : Bytes) -> InvIndex raise @core.MetaError {
  let body_end = inv_validate(data)
  let p1 = inv_skip_table(data, 8, body_end)
  let (p2, fields) = inv_decode_table(data, p1, body_end)
  if p2 != body_end {
    raise @core.MetaError::Truncated(p2)
  }
  { terms: @hashmap.HashMap::HashMap([]), fields, sorted_terms: [], }
}

///|
/// Decode only the term table (`search --inverted`): the field-column table is
/// not parsed.
pub fn decode_inv_terms(data : Bytes) -> InvIndex raise @core.MetaError {
  let body_end = inv_validate(data)
  let (p1, terms) = inv_decode_table(data, 8, body_end)
  if p1 > body_end {
    raise @core.MetaError::Truncated(p1)
  }
  { terms, fields: @hashmap.HashMap::HashMap([]), sorted_terms: [], }
}
