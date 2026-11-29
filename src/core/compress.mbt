///|
/// Run-length encoding for segment data. A run of three or more identical bytes
/// is stored as `0xFF count byte`; a literal `0xFF` is stored as
/// `0xFF 0x00 0xFF`. So `0xFF` never appears as a plain byte and every other
/// byte passes through unchanged.
pub fn rle_compress(data : Bytes) -> Bytes {
  let out = @buffer.Buffer::Buffer()
  let n = data.length()
  let mut i = 0
  while i < n {
    let b = data.at(i)
    let mut j = i + 1
    while j < n && data.at(j) == b && j - i < 255 {
      j = j + 1
    }
    let run = j - i
    if run >= 3 {
      out.write_byte((0xFF : Byte))
      out.write_byte(run.to_byte())
      out.write_byte(b)
    } else {
      let mut k = 0
      while k < run {
        if b == (0xFF : Byte) {
          out.write_byte((0xFF : Byte))
          out.write_byte((0 : Byte))
          out.write_byte((0xFF : Byte))
        } else {
          out.write_byte(b)
        }
        k = k + 1
      }
    }
    i = j
  }
  out.to_bytes()
}

///|
/// Inverse of `rle_compress`. `raw_len` bounds the expected output length and
/// guards against a corrupt or truncated stream. The output is allocated once
/// at the known size and written by index — a growable buffer's per-byte push
/// dominated decompression time on compressed segments (3.3). A run that
/// would overflow the bound is clamped, so a corrupt stream cannot write past
/// the allocation.
pub fn rle_decompress(data : Bytes, raw_len : Int64) -> Bytes raise MetaError {
  if raw_len < 0 || raw_len > (0x7FFFFFFF : Int64) {
    raise MetaError::Truncated(0)
  }
  let out : FixedArray[Byte] = FixedArray::make(raw_len.to_int(), b'\x00')
  let n = data.length()
  let mut i = 0
  let mut produced : Int32 = 0
  while i < n && produced < raw_len.to_int() {
    let b = data.at(i)
    if b == (0xFF : Byte) {
      if i + 2 >= n {
        raise MetaError::Truncated(i)
      }
      let count = data.at(i + 1).to_int()
      let val = data.at(i + 2)
      let avail = raw_len.to_int() - produced
      let run = if count == 0 {
        1
      } else if count < avail {
        count
      } else {
        avail
      }
      let mut k = 0
      while k < run {
        out[produced] = val
        produced = produced + 1
        k = k + 1
      }
      i = i + 3
    } else {
      out[produced] = b
      produced = produced + 1
      i = i + 1
    }
  }
  Bytes::from_fixedarray(out, len=produced)
}

///|
/// LZSS window size (bytes of history a match may reference).
const LZ_WINDOW : Int32 = 4096

///|
/// Minimum match length worth encoding.
const LZ_MIN_MATCH : Int32 = 3

///|
/// Maximum match length (fits in 4 bits with `LZ_MIN_MATCH` subtracted).
const LZ_MAX_MATCH : Int32 = 18

///|
/// Maximum number of backward candidates probed per position (a soft cap that
/// trades a little ratio for bounded encode time).
const LZ_MAX_CHAIN : Int32 = 256

///|
/// Hash of the three bytes at `pos` into the 4096-bucket chain table.
fn lz_hash3(data : Bytes, pos : Int32) -> Int32 {
  let a = data.at(pos).to_int()
  let b = data.at(pos + 1).to_int()
  let c = data.at(pos + 2).to_int()
  ((a << 4) ^ (b << 8) ^ c) & 4095
}

///|
/// Best match for `data[pos..]` using a hash chain over the 4 KiB window,
/// scanning at most `LZ_MAX_CHAIN` candidates and inserting `pos` afterwards.
/// The previous linear back-scan only looked at the last 64 positions, so
/// repeated log lines further apart never matched and "compression" could
/// even grow the segment. Returns `(distance, length)`; distance 0 means no
/// match of at least `LZ_MIN_MATCH`.
fn lz_find_match(
  data : Bytes,
  pos : Int32,
  n : Int32,
  head : FixedArray[Int32],
  prev : FixedArray[Int32],
) -> (Int32, Int32) {
  let remaining = n - pos
  let max_len = if remaining > LZ_MAX_MATCH { LZ_MAX_MATCH } else { remaining }
  if max_len < LZ_MIN_MATCH {
    return (0, 0)
  }
  let start = if pos > LZ_WINDOW { pos - LZ_WINDOW } else { 0 }
  let h = lz_hash3(data, pos)
  let mut cand = head[h]
  let mut best_len = 0
  let mut best_dist = 0
  let mut tries = 0
  while cand >= start && cand >= 0 && tries < LZ_MAX_CHAIN {
    if data.at(cand) == data.at(pos) {
      let mut l = 1
      while l < max_len && data.at(cand + l) == data.at(pos + l) {
        l = l + 1
      }
      if l > best_len {
        best_len = l
        best_dist = pos - cand
        if l == max_len {
          break
        }
      }
    }
    cand = prev[cand]
    tries = tries + 1
  }
  prev[pos] = head[h]
  head[h] = pos
  if best_len >= LZ_MIN_MATCH {
    (best_dist, best_len)
  } else {
    (0, 0)
  }
}

///|
/// LZSS compression over a 4 KiB window. Output is a sequence of blocks, each
/// an 8-bit flag byte (1 = match, 0 = literal) followed by its tokens: a match
/// is two little-endian bytes holding `(dist-1)` in 12 bits and `(len-3)` in 4.
pub fn lz_compress(data : Bytes) -> Bytes {
  let out = @buffer.Buffer::Buffer()
  let n = data.length()
  // Hash-chain window (3-byte buckets) instead of a 64-entry linear scan.
  let head : FixedArray[Int32] = FixedArray::make(4096, -1)
  let prev : FixedArray[Int32] = FixedArray::make(n, -1)
  let mut i = 0
  while i < n {
    let tokens = @buffer.Buffer::Buffer()
    let mut flag : Int32 = 0
    let mut bit = 0
    while bit < 8 && i < n {
      let (dist, len) = lz_find_match(data, i, n, head, prev)
      if dist > 0 {
        flag = flag | (1 << bit)
        let v = ((dist - 1) & 0xFFF) | ((len - 3) << 12)
        tokens.write_byte((v & 0xFF).to_byte())
        tokens.write_byte(((v >> 8) & 0xFF).to_byte())
        i = i + len
      } else {
        tokens.write_byte(data.at(i))
        i = i + 1
      }
      bit = bit + 1
    }
    let flagbuf = @buffer.Buffer::Buffer()
    flagbuf.write_byte(flag.to_byte())
    out.write_bytes(flagbuf.to_bytes())
    out.write_bytes(tokens.to_bytes())
  }
  out.to_bytes()
}

///|
/// Inverse of `lz_compress`. `raw_len` bounds the expected output length and
/// guards against a corrupt or truncated stream. The output is allocated once
/// at the known size and written by index; back-references read that array
/// directly. A growable-Array push loop (plus the final slice copy) dominated
/// decompression time and doubled compressed-segment query latency (3.3), so
/// this is the hot path's shape. A truncated stream yields the bytes produced
/// so far, matching the old behavior.
pub fn lz_decompress(data : Bytes, raw_len : Int64) -> Bytes raise MetaError {
  if raw_len < 0 || raw_len > (0x7FFFFFFF : Int64) {
    raise MetaError::Truncated(0)
  }
  let out : FixedArray[Byte] = FixedArray::make(raw_len.to_int(), b'\x00')
  let n = data.length()
  let limit = raw_len.to_int()
  let mut pos = 0
  let mut produced : Int32 = 0
  while pos < n && produced < limit {
    let flags = data.at(pos).to_int()
    pos = pos + 1
    let mut bit = 0
    while bit < 8 && pos < n && produced < limit {
      if (flags & (1 << bit)) != 0 {
        if pos + 2 > n {
          raise MetaError::Truncated(pos)
        }
        let v = data.at(pos).to_int() | (data.at(pos + 1).to_int() << 8)
        let dist = (v & 0xFFF) + 1
        let len = ((v >> 12) & 0xF) + 3
        pos = pos + 2
        let start = produced - dist
        if start < 0 {
          raise MetaError::Truncated(pos)
        }
        let mut k = 0
        while k < len && produced < limit {
          out[produced] = out[start + k]
          produced = produced + 1
          k = k + 1
        }
      } else {
        if pos >= n {
          raise MetaError::Truncated(pos)
        }
        out[produced] = data.at(pos)
        pos = pos + 1
        produced = produced + 1
      }
      bit = bit + 1
    }
  }
  Bytes::from_fixedarray(out, len=produced)
}

///|
/// Columnar record codec (3.3): instead of compressing the row stream as one
/// buffer, split a segment into homogeneous columns — delete flags, offset
/// deltas, timestamp deltas, a key dictionary plus per-record key indices,
/// value lengths and the concatenated values — and LZSS each column
/// separately. The fixed 33-byte row header (length, offset, timestamp, key
/// and value lengths, CRC) and the repeated keys nearly vanish; only the
/// payload remains, so a log segment typically shrinks several times more
/// than the same bytes compressed as a row stream. The decoder rebuilds the
/// canonical row bytes, so every reader (scan/query/verify/fsck) keeps the
/// existing record format and correctness checks unchanged.
const COL_MAGIC : UInt32 = 0x33434C4D

///|
const COL_VERSION : UInt32 = 1

///|
const COL_SECTIONS : Int32 = 6

///|
const COL_HEADER : Int32 = 12 + COL_SECTIONS * 8

///|
fn col_write_uvarint(buf : @buffer.Buffer, v : UInt64) -> Unit {
  let mut x = v
  while x >= (0x80 : UInt64) {
    buf.write_byte(((x & (0x7F : UInt64)) | (0x80 : UInt64)).to_int().to_byte())
    x = x >> 7
  }
  buf.write_byte(x.to_int().to_byte())
}

///|
fn col_read_uvarint(
  data : Bytes,
  pos : Int32,
  end : Int32,
) -> (UInt64, Int32) raise MetaError {
  let mut x : UInt64 = 0
  let mut shift = 0
  let mut p = pos
  let mut go = true
  while go {
    if p >= end {
      raise MetaError::Truncated(p)
    }
    let b = data.at(p).to_int()
    x = x | ((b & 0x7F).to_uint64() << shift)
    p = p + 1
    if b < 0x80 {
      go = false
    } else {
      shift = shift + 7
      if shift > 63 {
        raise MetaError::Truncated(p)
      }
    }
  }
  (x, p)
}

///|
fn col_zigzag_encode(x : Int64) -> UInt64 {
  ((x << 1) ^ (x >> 63)).reinterpret_as_uint64()
}

///|
fn col_zigzag_decode(v : UInt64) -> Int64 {
  let low = (v & (1 : UInt64)).reinterpret_as_int64()
  let half = (v >> 1).reinterpret_as_int64()
  half ^ ((0 : Int64) - low)
}

///|
fn col_read_u32(data : Bytes, pos : Int32) -> UInt32 {
  data.at(pos).to_uint() |
  (data.at(pos + 1).to_uint() << 8) |
  (data.at(pos + 2).to_uint() << 16) |
  (data.at(pos + 3).to_uint() << 24)
}

///|
/// Compress a raw record stream into the columnar frame. Returns `None` when
/// the bytes are not a valid record stream (torn tail, bad CRC): the caller
/// then falls back to the row-stream LZSS codec rather than failing the
/// maintenance pass.
pub fn columnar_compress(data : Bytes) -> Bytes? {
  let n = data.length()
  let flags = @buffer.Buffer::Buffer()
  let offsets = @buffer.Buffer::Buffer()
  let timestamps = @buffer.Buffer::Buffer()
  let key_indices = @buffer.Buffer::Buffer()
  let value_lens = @buffer.Buffer::Buffer()
  let values = @buffer.Buffer::Buffer()
  let dict : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
  let keys : Array[Bytes] = []
  let mut pos = 0
  let mut count = 0
  let mut prev_offset : UInt64 = 0
  let mut prev_ts : Int64 = 0
  let mut flag_byte : Int32 = 0
  while pos < n {
    let decoded : (Record, Int32)? = Some(decode_record(data, pos)) catch {
      _ => None
    }
    let (rec, next) = match decoded {
      Some(x) => x
      None => return None
    }
    if rec.is_delete() {
      flag_byte = flag_byte | (1 << (count % 8))
    }
    if count % 8 == 7 {
      flags.write_byte(flag_byte.to_byte())
      flag_byte = 0
    }
    if count == 0 {
      col_write_uvarint(offsets, rec.offset)
      col_write_uvarint(timestamps, col_zigzag_encode(rec.timestamp))
    } else {
      col_write_uvarint(offsets, rec.offset - prev_offset)
      col_write_uvarint(timestamps, col_zigzag_encode(rec.timestamp - prev_ts))
    }
    prev_offset = rec.offset
    prev_ts = rec.timestamp
    let key_idx = match dict.get(rec.key) {
      Some(i) => i
      None => {
        let i = keys.length()
        dict.set(rec.key, i)
        keys.push(rec.key)
        i
      }
    }
    col_write_uvarint(key_indices, key_idx.to_uint64())
    col_write_uvarint(value_lens, rec.value.length().to_uint64())
    values.write_bytes(rec.value)
    pos = next
    count = count + 1
  }
  if pos != n {
    return None
  }
  if flag_byte != 0 || count % 8 != 0 {
    flags.write_byte(flag_byte.to_byte())
  }
  let key_dict = @buffer.Buffer::Buffer()
  col_write_uvarint(key_dict, keys.length().to_uint64())
  for k in keys {
    col_write_uvarint(key_dict, k.length().to_uint64())
    key_dict.write_bytes(k)
  }
  key_dict.write_bytes(key_indices.to_bytes())
  let sections : Array[Bytes] = [
    flags.to_bytes(),
    offsets.to_bytes(),
    timestamps.to_bytes(),
    key_dict.to_bytes(),
    value_lens.to_bytes(),
    values.to_bytes(),
  ]
  let payloads : Array[Bytes] = []
  let comp_lens : Array[Int32] = []
  for s in sections {
    let packed = lz_compress(s)
    if packed.length() < s.length() {
      payloads.push(packed)
      comp_lens.push(packed.length())
    } else {
      payloads.push(s)
      comp_lens.push(0)
    }
  }
  let out = @buffer.Buffer::Buffer()
  out.write_uint_le(COL_MAGIC)
  out.write_uint_le(COL_VERSION)
  out.write_uint_le(count.reinterpret_as_uint())
  let mut i = 0
  while i < COL_SECTIONS {
    out.write_uint_le(sections[i].length().reinterpret_as_uint())
    out.write_uint_le(comp_lens[i].reinterpret_as_uint())
    i = i + 1
  }
  for p in payloads {
    out.write_bytes(p)
  }
  Some(out.to_bytes())
}

///|
/// Inverse of `columnar_compress`: rebuild the canonical row stream. Every
/// length and index is bounds-checked against its column, so a corrupt frame
/// raises instead of over-reading; the caller maps the error onto the same
/// `Corrupt` failure the row-stream codecs produce.
pub fn columnar_decompress(
  data : Bytes,
  raw_len : Int64,
) -> Bytes raise MetaError {
  if raw_len < 0 || raw_len > (0x7FFFFFFF : Int64) {
    raise MetaError::Truncated(0)
  }
  let total = data.length()
  if total < COL_HEADER {
    raise MetaError::Truncated(total)
  }
  if col_read_u32(data, 0) != COL_MAGIC {
    raise MetaError::BadMagic
  }
  let version = col_read_u32(data, 4)
  if version != COL_VERSION {
    raise MetaError::BadVersion(version)
  }
  let count = col_read_u32(data, 8).reinterpret_as_int()
  if count < 0 {
    raise MetaError::Truncated(8)
  }
  let raw_lens : Array[Int32] = []
  let comp_lens : Array[Int32] = []
  let mut h = 12
  let mut i = 0
  while i < COL_SECTIONS {
    let rl = col_read_u32(data, h).reinterpret_as_int()
    let cl = col_read_u32(data, h + 4).reinterpret_as_int()
    if rl < 0 || cl < 0 {
      raise MetaError::Truncated(h)
    }
    raw_lens.push(rl)
    comp_lens.push(cl)
    h = h + 8
    i = i + 1
  }
  let mut payload_at = COL_HEADER
  let sections : Array[Bytes] = []
  i = 0
  while i < COL_SECTIONS {
    let rl = raw_lens[i]
    let cl = comp_lens[i]
    let stored = if cl == 0 { rl } else { cl }
    if stored > total - payload_at {
      raise MetaError::Truncated(payload_at)
    }
    let packed = slice(data, payload_at, payload_at + stored)
    payload_at = payload_at + stored
    let raw = if cl == 0 {
      packed
    } else {
      lz_decompress(packed, rl.to_int64())
    }
    if raw.length() != rl {
      raise MetaError::Truncated(payload_at)
    }
    sections.push(raw)
    i = i + 1
  }
  if payload_at != total {
    raise MetaError::Truncated(payload_at)
  }
  if count == 0 {
    if raw_len != 0 {
      raise MetaError::Truncated(0)
    }
    return []
  }
  let flags = sections[0]
  let offs = sections[1]
  let tss = sections[2]
  let keysec = sections[3]
  let vlens = sections[4]
  let values = sections[5]
  let flag_bytes = (count + 7) / 8
  if flags.length() < flag_bytes {
    raise MetaError::Truncated(0)
  }
  let key_end = keysec.length()
  let (nkeys_u, kp0) = col_read_uvarint(keysec, 0, key_end)
  let mut kp = kp0
  if nkeys_u > (1 : UInt64) << 24 {
    raise MetaError::Truncated(kp)
  }
  let nkeys = nkeys_u.to_int()
  let dict : Array[Bytes] = []
  let mut ki = 0
  while ki < nkeys {
    let (klen_u, np) = col_read_uvarint(keysec, kp, key_end)
    kp = np
    if klen_u > (1 : UInt64) << 24 || klen_u.to_int() > key_end - kp {
      raise MetaError::Truncated(kp)
    }
    let klen = klen_u.to_int()
    dict.push(slice(keysec, kp, kp + klen))
    kp = kp + klen
    ki = ki + 1
  }
  let out : FixedArray[Byte] = FixedArray::make(raw_len.to_int(), b'\x00')
  let limit = raw_len.to_int()
  let mut op = 0
  let mut fp = 0
  let mut offp = 0
  let mut tsp = 0
  let mut vlenp = 0
  let mut vpos = 0
  let mut offset : UInt64 = 0
  let mut ts : Int64 = 0
  let mut idx = 0
  while idx < count {
    let is_delete = (flags.at(idx / 8).to_int() & (1 << (idx % 8))) != 0
    let (off_v, nop) = col_read_uvarint(offs, offp, offs.length())
    offp = nop
    if idx == 0 {
      offset = off_v
    } else {
      offset = offset + off_v
    }
    let (ts_v, ntp) = col_read_uvarint(tss, tsp, tss.length())
    tsp = ntp
    if idx == 0 {
      ts = col_zigzag_decode(ts_v)
    } else {
      ts = ts + col_zigzag_decode(ts_v)
    }
    let (key_v, nkp) = col_read_uvarint(keysec, kp, key_end)
    kp = nkp
    if key_v >= nkeys.to_uint64() {
      raise MetaError::Truncated(kp)
    }
    let key = dict[key_v.to_int()]
    let (vlen_v, nvp) = col_read_uvarint(vlens, vlenp, vlens.length())
    vlenp = nvp
    if vlen_v > (0x7FFFFFFF : UInt64) {
      raise MetaError::Truncated(vlenp)
    }
    let vlen = vlen_v.to_int()
    if vlen > values.length() - vpos {
      raise MetaError::Truncated(vpos)
    }
    let klen = key.length()
    let body_len = 25 + klen + vlen
    if body_len + 8 > limit - op {
      raise MetaError::Truncated(op)
    }
    out.unsafe_write_uint32_le(op, body_len.reinterpret_as_uint())
    let body = op + 4
    out[body] = if is_delete { (1 : Byte) } else { (0 : Byte) }
    out.unsafe_write_uint64_le(body + 1, offset)
    out.unsafe_write_uint64_le(body + 9, ts.reinterpret_as_uint64())
    out.unsafe_write_uint32_le(body + 17, klen.reinterpret_as_uint())
    out.unsafe_write_uint32_le(body + 21, vlen.reinterpret_as_uint())
    out.blit_from_bytes(body + 25, key, 0, klen)
    out.blit_from_bytes(body + 25 + klen, values, vpos, vlen)
    let crc = crc32_fixed_range(out, body, body + 25 + klen + vlen)
    out.unsafe_write_uint32_le(body + 25 + klen + vlen, crc)
    op = body + body_len + 4
    vpos = vpos + vlen
    idx = idx + 1
    fp = fp + 1
  }
  if fp != count || op != limit || vpos != values.length() {
    raise MetaError::Truncated(op)
  }
  Bytes::from_fixedarray(out, len=limit)
}
