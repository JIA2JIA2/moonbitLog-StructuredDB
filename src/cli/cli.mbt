///|
/// Command-line front end for the append-only event log. Runs on the native
/// target with a directory of `*.log` segment files as its store.
///
/// Usage:
///   moonlog <command> <dir> [args...]
///
/// Commands:
///   put <dir> <key> <value> [--ts <ms>] [--idempotent] [--dedup-id <id>]
///                                    append a key/value record; with
///                                    --idempotent a repeated (key, value) is
///                                    recognized and skipped; --dedup-id makes
///                                    it an explicit unique ID: a repeated ID
///                                    is skipped even with a different value
///   put-if <dir> <key> <expected|-> <value>
///                                    append only if live value == expected
///   put-batch <dir> <k> <v> ...      append several key/value records at once
///   delete <dir> <key>               append a tombstone for a key
///   get <dir> <offset>               fetch one record by offset
///   scan <dir> [from] [to] [--timeout ms]
///                                    list records in [from, to); forced time
///                                    range via --since/--until/--require-time
///   scan-prefix <dir> <prefix> [--timeout ms]
///                                    list live keys beginning with a prefix
///                                    (forced time range --since/--until)
///   scan-range <dir> <lo> [hi] [--timeout ms]
///                                    list live keys in [lo, hi), hi optional
///                                    (forced time range --since/--until)
///   scan-time <dir> <lo> <hi> [--timeout ms]
///                                    list records with timestamp in [lo, hi)
///   tail <dir> <n> [--timeout ms]    list the most recent n records
///   recover <dir>                    open + recover, then report counts
///   prune <dir> <keep-segments>      keep only the newest segments
///   prune-bytes <dir> <bytes>        drop oldest segments over a byte budget
///   prune-before <dir> <timestamp>   drop segments last updated before a time
///   prune-expired <dir> <ttl>        drop segments last updated before now-ttl
///   prune-superseded <dir>           drop segments fully superseded by later records
///   ttl-expire <dir> [--dry-run] [--json]
///                                    differentiated-TTL expiry per <dir>/TTL;
///                                    whole expired segments are reclaimed and
///                                    mixed segments locally compacted; applied
///                                    runs append counts to TTL_AUDIT
///   ttl-audit <dir> [--since ms] [--until ms] [--limit N]
///              [--json] [--verify]   query the TTL_AUDIT trail (events,
///                                    trigger, counts, policy); rotations
///                                    (TTL_AUDIT.N) are included; --verify
///                                    reports line and chain integrity
///   replicate <src> <dst> [--follow] [--allow-trim]
///                                    incrementally mirror the source log into
///                                    a complete replica directory (--follow
///                                    repeats on an interval and only warns
///                                    while the source is down); a promoted
///                                    replica rejects forward sync so outage
///                                    writes are never trimmed; a sync that
///                                    would trim data the replica holds
///                                    beyond the source, or overwrite a diverged
///                                    common prefix (same offsets, different
///                                    records), is refused unless --allow-trim
///                                    confirms the source wins
///   ha-failover <primary> <replica> [--active <link>] [--json]
///              [--force] [--other-replicas <csv>]
///                                    promote the replica (role=primary),
///                                    mark a reachable old primary standby and
///                                    atomically repoint the stable link;
///                                    refused while the primary is reachable or
///                                    the replica is already primary (--force
///                                    overrides); reports the replica's lag
///                                    against the old primary (null when the
///                                    primary is down — the outage writes
///                                    return via ha-rebalance);
///                                    --other-replicas marks the remaining
///                                    replicas standby and reports their lag
///   ha-status <primary> [replica] [--json]
///                                    show roles, reachability, switch time —
///                                    and, with a replica, the lag in offsets
///   ha-rebalance <old-primary> <new-primary> [--json]
///                                    mirror the promoted primary back onto the
///                                    old directory and mark it standby;
///                                    reports how many records existed only on
///                                    the old directory (diverged writes) and
///                                    are discarded by the switch
///   ha-watch <primary> <replica> --active <link>
///            [--interval ms] [--fail-threshold N] [--json] [--once]
///            [--no-rebalance]
///                                    promote automatically after N failed or
///                                    unreadable probes; by default keep
///                                    watching and run ha-rebalance when the
///                                    old primary returns (--no-rebalance
///                                    exits right after promotion)
///   tier-policy <dir> [--cold-dir <abs>] [--warm N] [--json]
///                                    show or persist the directory-level
///                                    tiering policy: maintain/serve then move
///                                    rolled segments beyond the warm count to
///                                    the cold-dir automatically (an explicit
///                                    `tier` run pins the policy too)
///   archive <dir> <file> [--list] [--extract --into <dir>]
///                                    pack a log directory into a single
///                                    self-contained archive file (CRC32) for
///                                    object-storage upload; list or extract
///                                    and restore its contents
///   merge <dir> <max-segments>       merge contiguous rolled segments
///   maintain <dir> <max-segments> [ttl]
///                                    merge + prune-superseded + compact-expired
///                                    + compress + fsck
///   serve <dir> <max-segments> [ttl] [--every ms] [--fsck-every N] [--once]
///                                    run maintenance periodically, with an
///                                    optional fast fsck every N cycles
///   follow <dir> [start|-|tail] [--once] [--commit] [--json]
///            [--name <cursor>] [--match <text>] [--level-min <lv>]
///            [--service <svc>] [--flush|--no-flush]
///                                    print new records as they are appended
///                                    (live tail); the filters narrow the
///                                    printed stream without moving the
///                                    cursor and understand JSON/KV values —
///                                    output is flushed each poll batch by
///                                    default, so the end-to-end latency is
///                                    bounded by the poll interval (default
///                                    200ms) even into a pipe or file;
///                                    --flush forces a per-record flush and
///                                    --no-flush restores full buffering;
///                                    the closing summary reports filtered
///                                    count and max live lag (with --json the
///                                    summary goes to stderr, keeping stdout
///                                    a clean JSONL stream)
///   ingest <dir> <file> [--follow] [--once] [--fifo] [--format lines|kv]
///                     [--key <name>] [--key-field <name>] [--ts-field <name>]
///                     [--cursor-name <name>]
///                     [--from <bytes>] [--batch N] [--interval ms]
///                     [--idempotent] [--dedup-field <name>]
///                     [--clock-skew <ms>] [--clock-skew-field <name>]
///                                    parse a log file into records (batch
///                                    import, or follow appended lines);
///                                    resumable via a path-encoded
///                                    `ingest-<encoded source path>` cursor
///                                    cursor; `--fifo` subscribes to a named
///                                    pipe instead (writers push batches) and
///                                    exits cleanly on SIGTERM/SIGINT after
///                                    flushing accepted lines;
///                                    with --idempotent replayed lines whose
///                                    (key, value) matches the latest record
///                                    are skipped; --dedup-field treats that
///                                    parsed field as a unique record ID (seen
///                                    IDs persist in <dir>/DEDUP, so a replay
///                                    is skipped even when its value differs);
///                                    --clock-skew adds a fixed timestamp
///                                    offset, --clock-skew-field reads a
///                                    per-record offset from that field (ms)
///   http <dir> [--port N] [--queue N] [--queue-bytes N] [--batch N]
///             [--backlog-alert N]
///             [--format lines|kv] [--key <name>] [--key-field <name>]
///             [--ts-field <name>] [--idempotent] [--dedup-field <name>]
///             [--clock-skew <ms>] [--clock-skew-field <name>]
///                                    HTTP push endpoint on 127.0.0.1 (POST /
///                                    or /push buffers into a bounded queue
///                                    and answers 202, or 429 + Retry-After
///                                    when the backlog (or the optional
///                                    --queue-bytes byte budget) is full —
///                                    explicit backpressure, no silent drops;
///                                    backlog beyond --backlog-alert emits one
///                                    WARN on entry and one RESOLVED when it
///                                    drains (/stats: pending, pending_peak,
///                                    rejected_requests/lines, backlog_alerts);
///                                    backlog drains at full speed with Batch
///                                    durability (one fsync per --batch);
///                                    /stats also reports
///                                    accepted/written/sampled_out counters
///                                    and duplicates; --dedup-field treats
///                                    that parsed field as a unique record ID
///                                    (repeated IDs are skipped even if the
///                                    payload differs);
///                                    GET /health, /stats. A connection that
///                                    stalls mid-request is bounded by a
///                                    per-read timeout plus a 10s request
///                                    deadline, so one slow client cannot
///                                    wedge the serial accept loop; a short
///                                    body is rejected with 400 instead of
///                                    persisting a truncated line)
///   parse-check <file> [--format lines|kv|json|template] [--template <tpl>]
///               [--sample N] [--json]
///                                    parse a sample log file with the same
///                                    extractors as ingest and report per-line
///                                    fields plus accuracy (parsed / lines);
///                                    read-only, useful to validate a template
///                                    or JSON shape before wiring a source
///   bench-write <dir> <count> [--batch N] [--sync always|batch|never]
///                [--prefix <p>] [--warmup N] [--target-qps N]
///                                    bulk-write benchmark: report the
///                                    write-path throughput (the final
///                                    durability flush is timed separately),
///                                    optionally after N warm-up records,
///                                    then reopen and verify no record was
///                                    lost; --target-qps turns the run into an
///                                    acceptance check that exits 1 when the
///                                    observed QPS misses the target
///   query <dir> [--since] [--until] [--level] [--level-min] [--level-max]
///              [--service] [--host] [--trace-id] [--contains]
///              [--where name=value] [--indexed] [--sort-by-time] [--json]
///              [--limit N] [--require-time] [--timeout ms] [--explain]
///                                    structured filtering with pushdown:
///                                    level equality/range (numeric OTel
///                                    severity bands included), service/host/
///                                    trace_id equality, an arbitrary
///                                    --where name=value equality, and time
///                                    bounds — all AND-combinable; --explain
///                                    reports what the storage layer executed
///   search <dir> <text> [--field key|value|both] [--ignore-case] [--limit N]
///                       [--from off] [--to off] [--inverted] [--wildcard]
///                       [--since <ms>] [--until <ms>] [--require-time]
///                       [--timeout <ms>]
///                                    full-text search over keys and/or values
///                                    (substring; --wildcard adds * and ?;
///                                    --inverted uses the ASCII term index for
///                                    single tokens; phrases and CJK queries
///                                    take the exact substring path); without
///                                    --since the search is scoped to the
///                                    default window (--since 0 for everything,
///                                    --require-time rejects unbounded scans);
///                                    shares the 4.6 guards with query
///                                    (concurrency slot, timeout, scan budget)
///                                    and stops at MOONLOG_MAX_RESULTS (default
///                                    1000) unless --limit is given
///                                    (--limit -1 removes the cap)
///   context <dir> <offset> [--before N] [--after N]
///                           [--trace-id <id|auto>] [--thread-id <id|auto>]
///                           [--service <svc>] [--sort-by-time] [--json]
///                           [--timeout ms]
///                                    print the records around one offset; with
///                                    correlation options only records sharing
///                                    the trace/thread (auto = extracted from
///                                    the anchor, KV or JSON) and service are
///                                    part of the context, skipping interleaved
///                                    traffic; --sort-by-time orders the window
///                                    by event time (ties keep offset order)
///   aggregate <dir> [--by key|value|kind|hour|prefix:N] [--kv-field <name>]
///                    [--match <text>] [--top N] [--json]
///                    [--quantile <field>] [--since <ts>] [--until <ts>]
///                    [--require-time]
///                                    multi-dimensional count aggregation;
///                                    with --quantile, report count/min/avg/
///                                    p50/p95/p99/max of the numeric field
///                                    per bucket instead of counts only;
///                                    field values may be KV or JSON;
///                                    default window is the last 24h
///                                    (--since 0 for everything), pushed
///                                    down to segment min_ts/max_ts; shares
///                                    the query slot/timeout/scan budget and
///                                    does not hold the writer lock
///   cluster <dir> [--match <text>] [--top N] [--stacks] [--json]
///               [--since <ts>] [--until <ts>] [--require-time]
///                                    error clustering by normalized template;
///                                    --stacks merges frame lines into the
///                                    nearest matched header (frames are kept
///                                    even when they do not match --match),
///                                    recognizes Java/Python/.NET/Node/Rust/Go
///                                    frames, and clusters JSON records by
///                                    their embedded stack field; --json
///                                    emits machine-readable clusters;
///                                    default window is the last 24h
///                                    (--since 0 for everything), pushed down
///                                    to segments; shares the query guards and
///                                    scans without the writer lock
///   trend <dir> [--bucket|--unit minute|hour|day] [--match <text>] [--width N]
///               [--since <ts>] [--until <ts>] [--json] [--require-time]
///               [--level-min <lv>] [--service <svc>]
///                                    time-bucket histogram as text bars
///                                    (--bucket and --unit are synonyms; the
///                                    documented form is --unit)
///                                    (or JSON lines with --json);
///                                    --level-min/--service narrow the stream
///                                    via the unified schema (JSON and KV);
///                                    default window is the last 24h
///                                    (--since 0 for everything), pushed
///                                    down to segments; shares the query
///                                    guards and scans without the writer lock
///   dashboard <dir> [--last sec] [--since ms] [--until ms]
///            [--bucket minute|hour|day] [--by service|level|host|key]
///            [--service <svc>] [--quantile-field <f>] [--top N] [--json]
///                                    ops panel for daily inspection (5.5):
///                                    volume/error histogram, per-bucket
///                                    latency trend (p50/p95/p99), window
///                                    totals, dimension breakdown; levels
///                                    normalize through the unified schema
///                                    (severity_number/PRIORITY fold onto the
///                                    band word, so one level is one
///                                    dimension), --service matches the
///                                    service value verbatim (checkout-api
///                                    and checkout_api stay distinct), and an
///                                    empty window prints a no-data line;
///                                    --since/--until drills into a
///                                    historical incident window
///   anomalies <dir> [--baseline sec] [--recent sec] [--since ms] [--until ms]
///            [--service <svc>] [--sigma N] [--min-count N] [--top N] [--json]
///                                    automatic anomaly detection (5.6) —
///                                    volume spikes, NEW error patterns vs
///                                    the baseline period, pattern spikes and
///                                    hour-of-day seasonal deviations; no
///                                    rules needed; the baseline minute
///                                    distribution includes quiet minutes (a
///                                    sparse/flat baseline still surfaces a
///                                    same-template burst; std=0 falls back
///                                    to a Poisson sqrt(mean) scale); KV/JSON
///                                    values, --service matches verbatim,
///                                    --since/--until for historical triage
///   audit <dir> [--actor <name>] [--action <cmd>] [--decision allow|deny]
///               [--since ms] [--until ms] [--limit N] [--json] [--all]
///               [--verify] [--rotate --keep N]
///                                    query the operation audit trail (6.3):
///                                    filter by actor/action/decision and
///                                    event-time window, newest first;
///                                    --json prints raw JSONL, --all includes
///                                    rotated files and their pin logs;
///                                    --verify checks line, prev-chain and
///                                    tail-anchor integrity (rotated tails
///                                    included) and exits 1 on any bad row,
///                                    broken chain or anchor mismatch, so
///                                    scripts can gate on it; http/serve
///                                    launches are audited too;
///                                    --rotate archives AUDIT

///|
///   alert <dir> <match> --threshold N [--window minute|hour|day]
///                   [--notify-file <path>] [--webhook <url>] [--json]
///                                    threshold alerting per UTC window
///   baseline <dir> [--match <text>] [--window minute|hour|day] [--sigma N]
///                    [--min-windows N] [--notify-file <path>] [--webhook <url>]
///                                    baseline anomaly detection (mean/stddev
///                                    z-score per window)
///   rbac <dir> init <token> | add <name> <token> <allow> | list
///            | remove <name> | check <command>
///                                    manage RBAC roles; once an RBAC file
///                                    exists every command needs a
///                                    MOONLOG_TOKEN role that allows it.
///                                    scope prefixes need a boundary (bare
///                                    proj-a does not match proj-ab/...);
///                                    empty token/scope, whitespace or
///                                    newlines in a field, and duplicate
///                                    names/tokens are refused at add/init
///   quota <dir> [--json] [--recalc]
///                                    show per-tenant write/storage/
///                                    query-concurrent/retain-days quotas
///                                    from <dir>/QUOTA; --recalc refreshes
///                                    the storage ledgers after compaction
///   backup <dir> <dst> [--json]      copy a snapshot into dst (incremental
///                                    when dst already holds an earlier backup)
///   restore <src> <dst> [--json]     materialize a backup into dst (rejects
///                                    a backup whose segments do not match
///                                    the manifest)
///   drill <dir> [--keep] [--json]    one-key recovery drill (6.5): backup ->
///                                    restore -> verify + full record-by-record
///                                    and sidecar byte reconciliation of
///                                    config/index/audit/batches -> report,
///                                    then clean up; a failed drill exits 1
///   selfmon <dir> [--json] [--exit-code]
///                                    independent health sweep (6.4): disk
///                                    watermark, writer backlog (crash
///                                    residue: a stale snapshot with
///                                    pending>0 warns), collection latency
///                                    (unknown while the writer lock is
///                                    busy), query failure rate; an unknown
///                                    dimension makes STATUS=warn instead
///                                    of a false ok; <=0 count/duration
///                                    thresholds fall back to defaults;
///                                    thresholds in SELFMON/thresholds;
///                                    --exit-code maps ok|warn|crit to 0|1|2
///   cursor <dir> <start|-> <limit>   poll a consumer cursor batch
///   cursor-lag <dir>                 report each cursor's consumption lag
///   version                          print the moonlog version
///   cursor-commit <dir> <position>   persist the consumer position
///   cursor-save <dir> <name> <pos>   persist a named consumer position
///   cursor-load <dir> <name>         read a named consumer position
///   cursor-list <dir>                list named consumer positions
///   cursor-drop <dir> <name>         delete a named consumer position
///   getkey <dir> <key>               fetch the latest value for a key
///   get-many <dir> <key> ...         fetch the latest value for several keys
///   getkey-live <dir> <key> <ttl>    fetch a value unless it has expired
///   has-key <dir> <key>              report presence via the segment Bloom filters
///   export <dir> <file>              write all records to a portable file
///   export-jsonl <dir> <file> [base64] [--timeout ms]
///                                    forced time range via --from/--until
///                                    and --require-time
///                                    write records as JSON Lines with
///                                    filters --prefix/--match/--from/--until
///                                    --level/--service/--host/--trace-id;
///                                    a cross-scope prefix is denied; text
///                                    mode always emits parseable JSON
///                                    (invalid UTF-8 bytes become \u00XX,
///                                    base64 is the lossless choice); large
///                                    exports stream to a temp file and are
///                                    renamed into place on success
///   purge <dir> <prefix> [--into <file>] [--json]
///                                    compliance erase (6.6): streamed,
///                                    parseable retention copy -> batch
///                                    tombstones -> physical compact -> verify
///                                    0 remaining (status=fail exits 1); the
///                                    prefix needs a boundary (proj-a does
///                                    not erase proj-ab/...); an empty prefix
///                                    needs --all (unscoped only)
///   import <dir> <file>              replay records from a portable file
///   compact <dir>                    rewrite the directory with live keys
///   compact-expired <dir> <ttl>      rewrite with live keys, dropping expired ones
///   compress <dir> [columnar|rle|lzss]
///                                    compress rolled-over segments (default
///                                    columnar: per-column LZSS)
///   tier <dir> <cold-dir> [--warm N] [--dry-run] [--json]
///                                    hot/warm/cold tiering: compress rolled
///                                    segments, move the oldest ones into
///                                    cold-dir behind symlinks (cold-dir must
///                                    be an absolute path; relative paths are
///                                    rejected because the symlink resolves
///                                    relative to the log directory)
///   fsck <dir> [fast] [--fix] [--dry-run]
///                                    verify integrity; --fix repairs what it
///                                    can; --dry-run only prints the repair plan
///   stats <dir> [json]               print record/segment counts (optionally JSON)
///   partitions <dir> [--unit day|hour] [--json]
///                                    group segments by event-time partition
///                                    bucket (segment count/records/bytes/UTC span)
///   partition-policy <dir> [day|hour|off] [--roll-size N] [--json]
///                                    show or persist the directory-level
///                                    partition policy: write commands without
///                                    --partition then roll partitions
///                                    automatically (explicit flags override);
///                                    --roll-size sets the segment size every
///                                    write path rolls at (3.1: single-partition
///                                    size is controllable; default 1 MiB)
///
///   schema-policy <dir> [on|off] [--json]
///                                    show or persist the directory-level
///                                    unified-schema policy (2.2): ingest/fifo/
///                                    http without --schema then normalize the
///                                    six canonical fields automatically
///                                    (--schema overrides, --no-schema opts out)
///
///   mask-policy <dir> [on|off] [--fields <csv>] [--json]
///                                    show or persist the directory-level
///                                    masking policy (2.4): ingest/fifo/http
///                                    mask through the built-in word list plus
///                                    the custom field names even when the
///                                    agent forgets --mask (--mask forces it
///                                    on regardless, --mask-fields merges)
///
///   meta-policy <dir> k=v,...|off [--json]
///                                    show or persist the directory-level
///                                    enrichment metadata (2.4): every
///                                    ingested value gets the pairs appended
///                                    (environment/version/region) unless the
///                                    run passes an explicit --meta
///
/// Writers take an exclusive directory lock; readers take a shared one, so a
/// CLI invocation never observes a half-written directory.
type CliLog = @log.Log[
  @backend_native.NativeFileLog,
  @backend_native.NativeFileLog,
]

///|
/// Shared options for every ingestion path (file, FIFO and HTTP push): the
/// parse format, field extraction rules and write behavior.
struct IngestOptions {
  format : String
  key_bytes : Bytes
  field_bytes : Bytes
  // Whether `--key-field` was given explicitly (the default "key" is
  // indistinguishable by value). A schema ingest (2.2) promotes the service
  // name to the key only when the caller did NOT pick a key field themselves
  // — an explicit `--key-field id` is the user's uniqueness contract, and the
  // kv-superseded pruning treats same-key rewrites as replaceable, so letting
  // the service name overwrite it made the deduplication silently fail and
  // `maintain` dropped whole segments of history (3.3 fifth round). With an
  // explicit key field the service still lands in the value (`service=<s>`
  // prefix on the normalized form), so `--service` filters keep working.
  key_field_explicit : Bool
  value_field_bytes : Bytes
  ts_field_bytes : Bytes?
  template_bytes : Bytes?
  batch_n : Int32
  idempotent : Bool
  // Explicit unique-ID dedup: when set, the parsed field with this name is a
  // record ID. Seen IDs are kept in `<dir>/DEDUP` and a repeated ID is skipped
  // even when the payload differs; the ID is also embedded in the value so the
  // set can be rebuilt from the log after a crash.
  dedup_field_bytes : Bytes?
  sampling : @core.SamplingConfig?
  from_bytes : Int64?
  schema : Bool
  clock_skew_ms : Int64
  // Per-record clock-skew offset field (milliseconds), added on top of the
  // global --clock-skew: deployments with several agents can carry each
  // source's drift in the line instead of one fixed offset.
  clock_skew_field_bytes : Bytes?
  mask : Bool
  mask_extra : Array[Bytes]
  meta_bytes : Bytes?
  partition_ms : Int64
  // 6.2: the HTTP push server accounts each tenant's write quota when the
  // request is accepted (202), so its drain path must not account again.
  skip_quota : Bool
  // 1.3: the HTTP drain already enforced the Bearer role's data scope per key
  // at admission. Re-checking it with the process environment's
  // MOONLOG_TOKEN here used to reject records that an unscoped Bearer client
  // had legitimately pushed (and killed the writer); the drain must trust the
  // admission-time check.
  skip_scope : Bool
  // Durability policy for this ingest pipeline. Commands keep the CLI default
  // (Always, MOONLOG_SYNC overridable); the HTTP drain uses Batch so backlog
  // recovery fsyncs once per --batch instead of once per line.
  sync : @log.SyncPolicy
}

///|
const ROLL_SIZE : Int64 = 1_048_576

///|
const MOONLOG_VERSION : String = "0.1.6"

///|
const USAGE : String = "usage: moonlog <put|put-if|put-batch|delete|get|getkey|get-many|getkey-live|has-key|scan|scan-prefix|scan-range|scan-time|tail|follow|ingest|http|parse-check|bench-write|search|query|context|aggregate|cluster|trend|alert|baseline|rbac|quota|drill|selfmon|recover|prune|prune-bytes|prune-before|prune-expired|prune-superseded|merge|maintain|serve|ttl-expire|ttl-audit|replicate|ha-failover|ha-status|ha-rebalance|ha-watch|archive|cursor|cursor-commit|cursor-lag|cursor-save|cursor-load|cursor-list|cursor-drop|export|export-jsonl|purge|import|compact|compact-expired|compress|tier|fsck|stats|partitions|partition-policy|schema-policy|tier-policy|mask-policy|meta-policy|backup|restore> <dir> [args]"

///|
fn now_ms() -> Int64 {
  @env.now().reinterpret_as_int64()
}

///|
fn bytes_to_string(b : Bytes) -> String {
  @utf8.decode(b) catch {
    _ => "<binary:" + b.length().to_string() + ">"
  }
}

///|
fn parse_offset(s : String) -> UInt64 raise @io.IoError {
  @string.parse_uint64(s) catch {
    _ => raise @io.IoError::Invalid("invalid offset: " + s)
  }
}

///|
fn parse_count(s : String) -> Int32 raise @io.IoError {
  @string.parse_int(s) catch {
    _ => raise @io.IoError::Invalid("invalid number: " + s)
  }
}

///|
/// Durability policy for the CLI, selected by `MOONLOG_SYNC`. It defaults to
/// `Always`, so a write command that returns has fsynced its data; set it to
/// `batch` to fsync once per batch / import, or `never` / `0` to rely on OS
/// writeback only.
fn desired_sync() -> @log.SyncPolicy {
  match @env.get_env_var("MOONLOG_SYNC") {
    Some(v) =>
      if v == "never" || v == "0" {
        @log.SyncPolicy::Never
      } else if v == "batch" {
        @log.SyncPolicy::Batch
      } else {
        @log.SyncPolicy::Always
      }
    None => @log.SyncPolicy::Always
  }
}

///|
/// Batch-entry sync policy (1.2 "批量提交"): batch-style entries (put-batch,
/// file/FIFO ingest, HTTP drain) persist once per batch instead of once per
/// record — the same semantics the HTTP drain has always had. An explicit
/// `MOONLOG_SYNC=never` still disables fsync entirely; single-record commands
/// keep the `Always` default.
fn batch_entry_sync() -> @log.SyncPolicy {
  match desired_sync() {
    @log.SyncPolicy::Never => @log.SyncPolicy::Never
    _ => @log.SyncPolicy::Batch
  }
}

///|
/// Smallest committed cursor position across the default and all named
/// cursors, or `None` when no cursor exists (nothing to protect).
fn min_cursor_guard(dir : String) -> UInt64? {
  let positions = @backend_native.list_cursor_positions(dir) catch { _ => [] }
  let mut min : UInt64? = (None : UInt64?)
  for pair in positions {
    let (name, pos) = pair
    // Ingest resumable-file positions live in CURSOR.ingest-<path> (or an
    // explicit --cursor name). They are source byte offsets, not log offsets:
    // treating one as a consumer guard pinned old segments and made TTL drop
    // only the first segment (a 10MB source position vs ~100k log offsets kept
    // 92k expired records alive). Skip the default ingest names and cursor
    // blobs carrying a source-tail suffix (`save_named_cursor_tail` appends
    // it; consumer cursors are the bare 16-byte position).
    if name.has_prefix("ingest-") {
      continue
    }
    if name.length() > 0 &&
      @backend_native.file_size(dir + "/CURSOR." + name) > 16 {
      continue
    }
    match min {
      Some(m) => if pos < m { min = Some(pos) }
      None => min = Some(pos)
    }
  }
  min
}

///|
/// Load or build a segment's inverted index on demand. Mode 1 reads only the
/// field-column table (`query --indexed`), mode 2 only the term table
/// (`search --inverted`), mode 0 the full index. A sidecar is decoded only
/// when it is fresh; otherwise the segment is rebuilt. The active segment is
/// rebuilt in memory (and its sidecar removed) on every use: it can grow
/// between calls, and a persisted index would silently miss the new records.
fn ensure_seg_inv(
  dir : String,
  seg : @segment.Segment[
    @backend_native.NativeFileLog,
    @backend_native.NativeFileLog,
  ],
  mode : Int32,
  active~ : Bool = false,
) -> Unit raise @io.IoError {
  if active {
    if @backend_native.has_segment_inv(dir, seg.base_offset) {
      @backend_native.remove_segment_inv(dir, seg.base_offset)
    }
    seg.build_inv_index()
    return
  }
  let satisfied = match seg.inv_index {
    None => false
    Some(_) =>
      if mode == 0 {
        seg.inv_mode == 0
      } else if mode == 1 {
        seg.inv_mode == 0 || seg.inv_mode == 1
      } else {
        seg.inv_mode == 0 || seg.inv_mode == 2
      }
  }
  let fresh = @backend_native.segment_inv_fresh(dir, seg.base_offset)
  if satisfied && fresh {
    return
  }
  if fresh &&
    @backend_native.load_segment_inv_mode(dir, seg.base_offset, seg, mode) {
    return
  }
  seg.ensure_inv_index()
  match seg.inv_index {
    Some(ix) =>
      @backend_native.save_segment_inv(dir, seg.base_offset, ix.encode())
    None => ()
  }
}

///|

///|
/// Partition unit in ms for `--partition day|hour|off` (0 = time partitioning
/// off).
fn parse_partition(s : String) -> Int64 raise @io.IoError {
  if s == "day" {
    (86_400_000 : Int64)
  } else if s == "hour" {
    (3_600_000 : Int64)
  } else if s == "off" {
    (0 : Int64)
  } else {
    raise @io.IoError::Invalid("invalid partition: " + s + " (day|hour|off)")
  }
}

///|
/// Directory-level partition policy `<dir>/PARTITION` (one line: day|hour|off).
/// Persisting it lets every write command roll partitions without repeating
/// `--partition`; an explicit flag still overrides it. A missing or malformed
/// file means off (safe fallback, no data impact).
const PARTITION_FILE : String = "PARTITION"

///|
fn partition_unit_name(ms : Int64) -> String {
  if ms == (86_400_000 : Int64) {
    "day"
  } else if ms == (3_600_000 : Int64) {
    "hour"
  } else {
    "off"
  }
}

///|
fn load_partition_policy(dir : String) -> Int64 {
  let path = dir + "/" + PARTITION_FILE
  if !@backend_native.file_exists(path) {
    return (0 : Int64)
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  for line in lines {
    let s = @utf8.decode_lossy(line).trim()
    if s == "day" {
      return (86_400_000 : Int64)
    }
    if s == "hour" {
      return (3_600_000 : Int64)
    }
  }
  (0 : Int64)
}

///|
/// Directory-level roll size from the `PARTITION` file's optional second
/// line (`roll <bytes>`, 3.1 "single-partition size is controllable").
/// Every write path opens the log through `open_log_sync`, so one persisted
/// value governs segment size everywhere without repeating `--roll-size`.
/// 0/absent means the built-in default (1 MiB).
fn load_roll_size(dir : String) -> Int64 {
  let path = dir + "/" + PARTITION_FILE
  if !@backend_native.file_exists(path) {
    return (0 : Int64)
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  let mut unit_seen = false
  for line in lines {
    let s = @utf8.decode_lossy(line).trim()
    if s.length() == 0 {
      continue
    }
    if s == "day" || s == "hour" || s == "off" {
      unit_seen = true
      continue
    }
    // `roll <bytes>` (byte-level prefix check: 'r','o','l','l',' ').
    if line.length() > 5 &&
      line.at(0).to_int() == 114 &&
      line.at(1).to_int() == 111 &&
      line.at(2).to_int() == 108 &&
      line.at(3).to_int() == 108 &&
      line.at(4).to_int() == 32 {
      let v = @string.parse_int64(
        @utf8.decode_lossy(@core.slice(line, 5, line.length())),
      ) catch {
        _ => (0 : Int64)
      }
      if v > 0 {
        return v
      }
      return 0
    }
    // First non-unit line without a `roll` prefix: the file is a bare unit
    // written by an older version — stop scanning.
    if unit_seen {
      return 0
    }
  }
  0
}

///|
/// Effective roll size for `dir`: the persisted `roll <bytes>` line when
/// present, else the built-in default.
fn effective_roll_size(dir : String) -> Int64 {
  let v = load_roll_size(dir)
  if v > 0 {
    v
  } else {
    ROLL_SIZE
  }
}

///|
fn save_partition_policy(
  dir : String,
  unit : String,
  roll : Int64,
) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let body = if roll > 0 {
    unit + "\nroll " + roll.to_string() + "\n"
  } else {
    unit + "\n"
  }
  @backend_native.write_file(dir + "/" + PARTITION_FILE, @utf8.encode(body))
}

///|
/// Directory-level unified-schema policy `<dir>/SCHEMA` (one line: on|off).
/// Persisting it turns the 2.2 schema normalization on for every ingestion
/// path (ingest/fifo/http) without repeating `--schema` — the cross-service
/// field agreement lives in the directory, not in each agent's command line.
/// An explicit `--schema` overrides it, `--no-schema` opts a single run out,
/// and a missing or malformed file means off (safe fallback).
const SCHEMA_FILE : String = "SCHEMA"

///|
fn load_schema_policy(dir : String) -> Bool {
  let path = dir + "/" + SCHEMA_FILE
  if !@backend_native.file_exists(path) {
    return false
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  for line in lines {
    if @utf8.decode_lossy(line).trim() == "on" {
      return true
    }
  }
  false
}

///|
fn save_schema_policy(dir : String, on : Bool) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  @backend_native.write_file(
    dir + "/" + SCHEMA_FILE,
    @utf8.encode(if on { "on\n" } else { "off\n" }),
  )
}

///|
/// Directory-level masking policy `<dir>/MASK` (2.4 fourth round): line 1 is
/// `on`/`off`, an optional second line `fields <csv>` adds custom sensitive
/// field names to the built-in word list. Persisting it turns masking on for
/// every ingestion path (ingest/fifo/http) without repeating `--mask` — the
/// no-plaintext agreement lives in the directory, not in each agent's command
/// line, so an agent that forgets the flag still cannot leak. An explicit
/// `--mask` forces it on regardless; a missing or malformed file means off
/// (safe fallback).
const MASK_FILE : String = "MASK"

///|
fn load_mask_policy(dir : String) -> (Bool, Array[Bytes]) {
  let path = dir + "/" + MASK_FILE
  if !@backend_native.file_exists(path) {
    return (false, [])
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  let mut on = false
  let fields : Array[Bytes] = []
  for line in lines {
    let s = @utf8.decode_lossy(line).trim().to_owned()
    if s == "on" {
      on = true
    } else if s.has_prefix("fields ") {
      for b in csv_to_bytes_list(s[7:].to_owned()) {
        if b.length() > 0 {
          fields.push(b)
        }
      }
    }
  }
  (on, fields)
}

///|
fn save_mask_policy(
  dir : String,
  on : Bool,
  fields_csv : String,
) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let buf = StringBuilder()
  buf.write_string(if on { "on\n" } else { "off\n" })
  if fields_csv.length() > 0 {
    let parts = split_comma(fields_csv)
    for p in parts {
      if @utf8.encode(p).length() == 0 {
        raise @io.IoError::Invalid("empty mask field name")
      }
    }
    buf.write_string("fields " + fields_csv + "\n")
  }
  @backend_native.write_file(
    dir + "/" + MASK_FILE,
    @utf8.encode(buf.to_string()),
  )
}

///|
/// Directory-level enrichment policy `<dir>/META` (2.4 fourth round): each
/// line (or comma-separated run) is a `k=v` pair appended to every ingested
/// value, like `--meta env=prod,version=1.2.0,region=cn-north` — the
/// environment/version/region metadata lives in the directory, not in each
/// agent's command line. An explicit `--meta` on the command line overrides
/// it for that run; a missing or malformed file means no metadata (safe
/// fallback).
const META_FILE : String = "META"

///|
fn load_meta_policy(dir : String) -> Bytes? {
  let path = dir + "/" + META_FILE
  if !@backend_native.file_exists(path) {
    return None
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  let csv = StringBuilder()
  let mut first = true
  for line in lines {
    let s = @utf8.decode_lossy(line).trim().to_owned()
    if s == "" || s == "off" {
      continue
    }
    if !first {
      csv.write_string(",")
    }
    first = false
    csv.write_string(s)
  }
  if csv.to_string().length() == 0 {
    return None
  }
  Some(parse_meta_pairs(csv.to_string())) catch {
    _ => None
  }
}

///|
fn save_meta_policy(dir : String, s : String) -> Unit raise @io.IoError {
  // Validate through the ingest parser first (k missing `=` must fail here,
  // not silently skip enrichment at ingest time).
  let pairs = parse_meta_pairs(s)
  ignore(@backend_native.ensure_dir(dir))
  let buf = StringBuilder()
  let mut first = true
  for part in split_comma(s) {
    if part.length() == 0 {
      continue
    }
    if !first {
      buf.write_string("\n")
    }
    first = false
    buf.write_string(part)
  }
  if first {
    // Every part was empty; keep the pair validation result referenced.
    ignore(pairs)
  }
  @backend_native.write_file(
    dir + "/" + META_FILE,
    @utf8.encode(buf.to_string()),
  )
}

///|
/// Directory-level tiering policy `<dir>/TIER` (3.6 third round): line 1 is
/// the absolute cold-dir, line 2 (optional) `warm <N>`. Persisting it lets
/// `maintain`/`serve` move rolled segments to the cold tier automatically —
/// the tiering used to live only in a manual `tier` invocation, so operators
/// who never ran it kept every rolled segment on hot storage. A missing or
/// malformed file means no automatic tiering (safe fallback).
const TIER_FILE : String = "TIER"

///|
/// (cold_dir, warm) from `<dir>/TIER`; ("", 0) when absent/malformed. An
/// empty first line or `off` disables automatic tiering.
fn load_tier_policy(dir : String) -> (String, Int64) {
  let path = dir + "/" + TIER_FILE
  if !@backend_native.file_exists(path) {
    return ("", 0)
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  let mut cold : String = ""
  let mut warm : Int64 = 1
  let mut seen_cold = false
  for line in lines {
    let s = @utf8.decode_lossy(line).trim().to_owned()
    if s.length() == 0 {
      continue
    }
    if !seen_cold {
      if s == "off" {
        return ("", 0)
      }
      cold = s
      seen_cold = true
      continue
    }
    // `warm <N>` — byte-level prefix check ('w','a','r','m',' ').
    if line.length() > 5 &&
      line.at(0).to_int() == 119 &&
      line.at(1).to_int() == 97 &&
      line.at(2).to_int() == 114 &&
      line.at(3).to_int() == 109 &&
      line.at(4).to_int() == 32 {
      let v = @string.parse_int64(
        @utf8.decode_lossy(@core.slice(line, 5, line.length())),
      ) catch {
        _ => 1
      }
      if v >= 0 {
        warm = v
      }
    }
  }
  if cold.length() == 0 || cold.at(0).to_int() != 47 {
    return ("", 0)
  }
  (cold, warm)
}

///|
fn save_tier_policy(
  dir : String,
  cold_dir : String,
  warm : Int64,
) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let body = if cold_dir == "off" || cold_dir.length() == 0 {
    "off\n"
  } else {
    // warm < 0 (no --warm given) keeps the persisted count — or the load
    // default of 1 when the policy file does not exist yet. An explicit
    // count, including 0, is written verbatim: a `warm 0` line is what
    // makes `tier_log_dir` move every rolled segment to the cold tier.
    let effective = if warm >= 0 {
      warm
    } else if @backend_native.file_exists(dir + "/" + TIER_FILE) {
      let (_, existing) = load_tier_policy(dir)
      existing
    } else {
      1
    }
    cold_dir + "\nwarm " + effective.to_string() + "\n"
  }
  @backend_native.write_file(dir + "/" + TIER_FILE, @utf8.encode(body))
}

///|
/// Show or persist the directory-level tiering policy (`TIER`). With no
/// options it prints the current policy; `--cold-dir <abs>` persists it so
/// `maintain`/`serve` tier rolled segments automatically (`off` clears);
/// `--warm N` sets how many newest rolled segments stay hot.
fn cmd_tier_policy(
  dir : String,
  cold_dir : String?,
  warm : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  match cold_dir {
    Some(c) => {
      if c != "off" && (c.length() == 0 || c.at(0).to_int() != 47) {
        raise @io.IoError::Invalid("cold-dir must be an absolute path: " + c)
      }
      save_tier_policy(dir, c, requested_warm(warm))
    }
    None => ()
  }
  let (cold, warm_n) = load_tier_policy(dir)
  if json {
    println(
      "{\"tier\":\"" +
      json_escape_str(cold) +
      "\",\"warm\":" +
      (if cold.length() == 0 { "0" } else { warm_n.to_string() }) +
      "}",
    )
  } else if cold.length() == 0 {
    println("tier: off (dir " + dir + ")")
  } else {
    println(
      "tier: " + cold + " (warm " + warm_n.to_string() + ", dir " + dir + ")",
    )
  }
}

///|
/// Parse an explicit `--warm <N>` (>= 0); absent keeps the persisted value
/// (sentinel -1). An explicit 0 is a real value — every rolled segment
/// tiers to cold — not "keep whatever was there".
fn requested_warm(s : String?) -> Int64 raise @io.IoError {
  match s {
    Some(v) => {
      let n = @string.parse_int64(v) catch {
        _ => raise @io.IoError::Invalid("invalid warm count: " + v)
      }
      if n < 0 {
        raise @io.IoError::Invalid(
          "invalid warm count: " + v + " (must be >= 0)",
        )
      }
      n
    }
    None => -1
  }
}

///|
/// Show or set the directory-level unified-schema policy (`SCHEMA`). With no
/// mode it prints the current policy; `on` persists normalization for later
/// write commands (ingest/fifo/http without `--schema`), `off` clears it.
fn cmd_schema_policy(
  dir : String,
  mode : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  match mode {
    Some(m) => {
      if m != "on" && m != "off" {
        raise @io.IoError::Invalid("invalid schema policy: " + m + " (on|off)")
      }
      save_schema_policy(dir, m == "on")
    }
    None => ()
  }
  let on = load_schema_policy(dir)
  if json {
    println("{\"schema\":\"" + (if on { "on" } else { "off" }) + "\"}")
  } else {
    println("schema: " + (if on { "on" } else { "off" }) + " (dir " + dir + ")")
  }
}

///|
/// `mask-policy <dir> [on|off] [--fields csv] [--json]` (2.4 fourth round):
/// show or persist the directory masking policy. With it on, every
/// ingestion path masks through the built-in word list plus the optional
/// custom fields, whether or not the agent passed `--mask`.
fn cmd_mask_policy(
  dir : String,
  mode : String?,
  fields_csv : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  let mut on : Bool? = None
  match mode {
    Some(m) => {
      if m != "on" && m != "off" {
        raise @io.IoError::Invalid("invalid mask policy: " + m + " (on|off)")
      }
      on = Some(m == "on")
    }
    None => ()
  }
  let (cur_on, cur_fields) = load_mask_policy(dir)
  let cur_csv = StringBuilder()
  let mut first = true
  for b in cur_fields {
    if !first {
      cur_csv.write_string(",")
    }
    first = false
    cur_csv.write_string(@utf8.decode(b) catch { _ => "" })
  }
  // An explicit --fields applies together with a mode (or alone, showing the
  // policy keeps working).
  let final_on = match on {
    Some(v) => v
    None => cur_on
  }
  let final_csv = match fields_csv {
    Some(v) => v
    None => cur_csv.to_string()
  }
  if on is Some(_) || fields_csv is Some(_) {
    save_mask_policy(dir, final_on, final_csv)
  }
  let (saved_on, saved_fields) = load_mask_policy(dir)
  let saved_csv = StringBuilder()
  let mut first2 = true
  for b in saved_fields {
    if !first2 {
      saved_csv.write_string(",")
    }
    first2 = false
    saved_csv.write_string(@utf8.decode(b) catch { _ => "" })
  }
  if json {
    println(
      "{\"mask\":\"" +
      (if saved_on { "on" } else { "off" }) +
      "\",\"fields\":\"" +
      saved_csv.to_string() +
      "\"}",
    )
  } else {
    println(
      "mask: " +
      (if saved_on { "on" } else { "off" }) +
      " fields: [" +
      saved_csv.to_string() +
      "] (dir " +
      dir +
      ")",
    )
  }
}

///|
/// `meta-policy <dir> k=v,...|off [--json]` (2.4 fourth round): show or
/// persist the directory enrichment metadata. Every ingestion path appends
/// the pairs to each ingested value unless the run passes an explicit
/// `--meta`; `off` clears the policy.
fn cmd_meta_policy(
  dir : String,
  content : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  match content {
    Some(s) =>
      if s == "off" {
        @backend_native.write_file(dir + "/" + META_FILE, b"")
        ignore(@backend_native.ensure_dir(dir))
      } else {
        save_meta_policy(dir, s)
      }
    None => ()
  }
  let meta = load_meta_policy(dir)
  if json {
    match meta {
      Some(m) => {
        let text = @utf8.decode(m) catch { _ => "" }
        println("{\"meta\":\"" + text + "\"}")
      }
      None => println("{\"meta\":null}")
    }
  } else {
    match meta {
      Some(m) => {
        let text = @utf8.decode(m) catch { _ => "" }
        println("meta: " + text + " (dir " + dir + ")")
      }
      None => println("meta: off (dir " + dir + ")")
    }
  }
}

///|
fn open_log_sync(
  dir : String,
  partition : Int64,
  policy : @log.SyncPolicy,
) -> CliLog raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let log = @backend_native.open_log_dir(
    dir,
    // 3.1: the persisted `roll <bytes>` line governs segment size for every
    // write path; absent, the built-in default applies.
    effective_roll_size(dir),
    sync=policy,
    partition_ms=partition,
  )
  log.set_cursor_guard(min_cursor_guard(dir))
  log
}

///|
/// Open the log for a command. A negative `partition` means "not specified":
/// the persisted PARTITION policy applies, so every writer that does not pass
/// `--partition` (delete, put-if, import, recover, ...) rolls time buckets
/// exactly like put/ingest. Passing 0 explicitly still disables partitioning.
fn open_log(dir : String, partition~ : Int64 = -1L) -> CliLog raise @io.IoError {
  let p = if partition < 0 { load_partition_policy(dir) } else { partition }
  open_log_sync(dir, p, desired_sync())
}

///|
fn close_log(log : CliLog) -> Unit {
  for seg in log.segments {
    seg.writer.close()
  }
}

///|
/// How long a CLI invocation waits for a busy directory lock before failing.
/// Overridable with `MOONLOG_LOCK_TIMEOUT` (milliseconds); defaults to 5000.
fn lock_timeout_ms() -> Int32 {
  match @env.get_env_var("MOONLOG_LOCK_TIMEOUT") {
    Some(v) => @string.parse_int(v) catch { _ => 5000 }
    None => 5000
  }
}

///|
/// Run `action` while holding the directory lock (exclusive for writers) and
/// return its result. Waits up to `lock_timeout_ms()` for a busy lock so
/// concurrent writers can queue.
fn[T] run_locked(
  dir : String,
  exclusive : Bool,
  action : () -> T raise @io.IoError,
) -> T raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let lock = @backend_native.DirLock::acquire_timeout(
    dir,
    exclusive,
    lock_timeout_ms(),
  )
  // Release on the error path too: a failing action (scope/quota rejection,
  // IO error) used to leak the flock, so every later writer in the same
  // process hit "syscall -1" until it died — which is exactly how a single
  // failed HTTP drain used to take the whole server down.
  let result = action() catch {
    e => {
      lock.release()
      raise e
    }
  }
  lock.release()
  result
}

///|
/// Open the log under a short shared lock, release the lock, then run the
/// read action against the opened snapshot (4.6). Segments are append-only
/// and the reader keeps its fds, so a scan no longer holds the directory
/// lock: one slow query cannot stall ingestion. New records appended after
/// the snapshot are simply outside this query's view (snapshot semantics);
/// a concurrent compaction may unlink a segment file, but the open fd keeps
/// the snapshot readable.
fn[T] run_read_snapshot(
  dir : String,
  action : (CliLog) -> T raise @io.IoError,
  lock_timeout~ : Int32 = lock_timeout_ms(),
) -> T raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let lock = @backend_native.DirLock::acquire_timeout(dir, false, lock_timeout)
  let log = open_log(dir) catch {
    e => {
      lock.release()
      raise e
    }
  }
  lock.release()
  let result = action(log)
  close_log(log)
  result
}

///|
fn print_record(rec : @core.Record) -> Unit {
  let kind = if rec.is_delete() { "DEL" } else { "PUT" }
  println(
    rec.offset.to_string() +
    " " +
    kind +
    " " +
    bytes_to_string(rec.key) +
    "=" +
    bytes_to_string(rec.value),
  )
}

///|
/// Two hex digits for a value below 256, used by JSON \u00XX escapes.
fn hex2(v : Int32) -> String {
  let d = fn(x : Int32) -> String {
    match x {
      0 => "0"
      1 => "1"
      2 => "2"
      3 => "3"
      4 => "4"
      5 => "5"
      6 => "6"
      7 => "7"
      8 => "8"
      9 => "9"
      10 => "a"
      11 => "b"
      12 => "c"
      13 => "d"
      14 => "e"
      _ => "f"
    }
  }
  d(v / 16) + d(v % 16)
}

///|
/// Escape a string for embedding in a JSON document: quotes, backslashes
/// and control characters are escaped; other characters pass through.
fn json_escape_str(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    let c = ch.to_int()
    if c == 34 {
      sb.write_string("\\\"")
    } else if c == 92 {
      sb.write_string("\\\\")
    } else if c == 10 {
      sb.write_string("\\n")
    } else if c == 13 {
      sb.write_string("\\r")
    } else if c == 9 {
      sb.write_string("\\t")
    } else if c == 8 {
      sb.write_string("\\b")
    } else if c == 12 {
      sb.write_string("\\f")
    } else if c < 32 {
      sb.write_string("\\u00" + hex2(c))
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Print one record as a single-line JSON object (the same shape as
/// `export-jsonl`'s text mode; keys and values are assumed to be UTF-8 text).
fn print_json_record(rec : @core.Record) -> Unit {
  println(
    "{\"offset\":" +
    rec.offset.to_string() +
    ",\"timestamp\":" +
    rec.timestamp.to_string() +
    ",\"kind\":\"" +
    (if rec.is_delete() { "delete" } else { "put" }) +
    "\",\"key\":\"" +
    json_escape_str(bytes_to_string(rec.key)) +
    "\",\"value\":\"" +
    json_escape_str(bytes_to_string(rec.value)) +
    "\"}",
  )
}

///|
fn ctx_is_sep(c : Int32) -> Bool {
  c == 46 || c == 45 || c == 95 || c == 64
}

///|
/// Field-name match that also accepts container-prefixed spellings
/// (`error.latency` for `--metric latency` — OTel exception attributes are
/// the real production shape, and the flat squash compared "errorlatency"
/// against "latency", silently dropping the metric from the evaluation).
/// Splits `a` on the ctx separators and compares every TAIL-segment run
/// against `b` squashed, so segment boundaries stay visible:
/// `myerrorlatency` (one segment) does not match.
fn ctx_name_tail_eq(a : Bytes, b : Bytes) -> Bool {
  let bsq = @buffer.Buffer::Buffer()
  let mut j = 0
  while j < b.length() {
    let c = b.at(j).to_int()
    if !ctx_is_sep(c) {
      if c >= 65 && c <= 90 {
        bsq.write_byte((c + 32).to_byte())
      } else {
        bsq.write_byte(c.to_byte())
      }
    }
    j = j + 1
  }
  let target = bsq.to_bytes()
  if target.length() == 0 {
    return false
  }
  // Every tail-segment start of `a`: a new segment begins after a separator
  // run, and the tail run is squashed the same way as `b`.
  let mut start = 0
  while start < a.length() {
    let key = @buffer.Buffer::Buffer()
    let mut i = start
    while i < a.length() {
      let c = a.at(i).to_int()
      if !ctx_is_sep(c) {
        if c >= 65 && c <= 90 {
          key.write_byte((c + 32).to_byte())
        } else {
          key.write_byte(c.to_byte())
        }
      }
      i = i + 1
    }
    if key.to_bytes() == target {
      return true
    }
    while start < a.length() && !ctx_is_sep(a.at(start).to_int()) {
      start = start + 1
    }
    while start < a.length() && ctx_is_sep(a.at(start).to_int()) {
      start = start + 1
    }
  }
  false
}

///|
/// ASCII case-insensitive byte equality for correlation identifiers.
fn ctx_bytes_eq_ci(a : Bytes, b : Bytes) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut i = 0
  while i < a.length() {
    let ca = a.at(i).to_int()
    let cb = b.at(i).to_int()
    let la = if ca >= 65 && ca <= 90 { ca + 32 } else { ca }
    let lb = if cb >= 65 && cb <= 90 { cb + 32 } else { cb }
    if la != lb {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Compare field names after ASCII lowercasing and dropping `.`, `-`, `_` and
/// `@`, so `trace_id`, `traceId` and `trace.id` are equivalent (same
/// normalization as the unified schema, 2.2).
fn ctx_name_eq(a : Bytes, b : Bytes) -> Bool {
  let mut ia = 0
  let mut ib = 0
  while true {
    while ia < a.length() && ctx_is_sep(a.at(ia).to_int()) {
      ia = ia + 1
    }
    while ib < b.length() && ctx_is_sep(b.at(ib).to_int()) {
      ib = ib + 1
    }
    if ia >= a.length() || ib >= b.length() {
      return ia >= a.length() && ib >= b.length()
    }
    let ca = a.at(ia).to_int()
    let cb = b.at(ib).to_int()
    let la = if ca >= 65 && ca <= 90 { ca + 32 } else { ca }
    let lb = if cb >= 65 && cb <= 90 { cb + 32 } else { cb }
    if la != lb {
      return false
    }
    ia = ia + 1
    ib = ib + 1
  }
  false
}

///|
/// Parse a record value into field pairs: JSON objects are flattened (2.1),
/// anything else uses the kv parser. A JSON value wrapped by a container
/// prefix (`2026-... stdout F {...}`) is still recognized, and trailing kv
/// pairs from `--meta` enrichment are merged — the shared extraction contract
/// lives in `@core.value_fields` so the `.inv` field columns (pre-filter)
/// and this filter side can never drift apart again (3.2 fifth round).
fn ctx_value_fields(value : Bytes) -> Array[(Bytes, Bytes)] {
  @core.value_fields(value)
}

///|
fn field_filter_match(
  fields : Array[(Bytes, Bytes)],
  ff : (Bytes, Bytes),
) -> Bool {
  let q_slot = @core.canonical_field(ff.0)
  for pair in fields {
    let p_slot = @core.canonical_field(pair.0)
    let km = if q_slot >= 0 && p_slot >= 0 {
      q_slot == p_slot
    } else {
      follow_lower_ascii(pair.0) == follow_lower_ascii(ff.0)
    }
    if km && follow_lower_ascii(pair.1) == follow_lower_ascii(ff.1) {
      return true
    }
  }
  false
}

///|
/// Custom `--field name=value` refinement (4.2 third round): the field name
/// resolves through the unified schema (2.2) so alias spellings hit the same
/// slot, unknown names compare literally (case-insensitive), and the value
/// compares case-insensitively (field columns store lowercase).

///|
fn ctx_field_from_pairs(
  fields : Array[(Bytes, Bytes)],
  names : Array[Bytes],
) -> Bytes? {
  // Two passes, exact spellings first: the tail-segment fallback (pass two)
  // must never shadow a top-level field the exact layers (slot or literal
  // squash, pass one) can name — with a single interleaved loop,
  // {"error":{"latency":100},"latency":777} returned 100 (the tail match on
  // the earlier flattened pair) while the reversed key order returned 777,
  // purely from JSON key order. Pass one sweeps every pair for an exact
  // spelling; pass two sweeps for the container-prefixed tail only when no
  // exact spelling exists anywhere.
  for pair in fields {
    let p_slot = @core.canonical_field(pair.0)
    for name in names {
      // The name matches through the canonical slot when both sides resolve
      // to one (trace_id vs trace.id / error.trace_id / traceId — the
      // container-prefixed OTel spelling used to miss: the literal squash
      // compares "errortraceid" against "traceid"), and falls back to the
      // case-insensitive literal squash for non-canonical names (thread_id
      // is not a 2.2 slot). The tail-segment match is the third layer for
      // free-form metric names that no slot covers: `--quantile-field
      // latency` against `error.latency` (OTel exception attributes) used
      // to yield zero samples, leaving the dashboard's latency trend
      // silently empty while the canonical-slot columns (level, service)
      // stayed correct (5.5 fourth round).
      let q_slot = @core.canonical_field(name)
      let km = if q_slot >= 0 && p_slot >= 0 {
        q_slot == p_slot
      } else {
        ctx_name_eq(pair.0, name)
      }
      if km {
        return Some(pair.1)
      }
    }
  }
  for pair in fields {
    let p_slot = @core.canonical_field(pair.0)
    for name in names {
      let q_slot = @core.canonical_field(name)
      if !(q_slot >= 0 && p_slot >= 0) && ctx_name_tail_eq(pair.0, name) {
        return Some(pair.1)
      }
    }
  }
  None
}

///|
/// Unified-schema field extraction for aggregate's grouping/quantile fields
/// (2.2/4.2 parity): the requested name resolves through the canonical slot
/// (severity/lvl → level, app → service, ...), so `--kv-field severity` hits
/// the same aliases as `query --where`; otherwise the name compares
/// case-insensitively and literally. The last matching pair wins (same
/// as the previous byte-exact behavior).
fn ctx_extract_field(pairs : Array[(Bytes, Bytes)], f : Bytes) -> Bytes? {
  let q_slot = @core.canonical_field(f)
  let mut found : Bytes? = None
  for pair in pairs {
    // Exact spelling first: it is the overwhelmingly common case and needs
    // only a length check plus ASCII compare. Canonicalizing every pair name
    // used to dominate aggregate/query field extraction even when the field
    // was spelled exactly as requested.
    if ctx_bytes_eq_ci(pair.0, f) {
      found = Some(pair.1)
    } else if q_slot >= 0 {
      let p_slot = @core.canonical_field(pair.0)
      if p_slot >= 0 && p_slot == q_slot {
        found = Some(pair.1)
      }
    }
  }
  found
}

///|
/// Extract up to two fields in one pass over the flattened pairs (5.1):
/// `aggregate` needs the grouping field and the quantile field from the same
/// record, and two separate `ctx_extract_field` calls walked the pairs and
/// canonicalized every name twice. The last matching pair wins, matching
/// `ctx_extract_field`. Either target may be absent; a shared target is
/// resolved for both slots.
fn ctx_extract_two_fields(
  pairs : Array[(Bytes, Bytes)],
  f1 : Bytes?,
  f2 : Bytes?,
) -> (Bytes?, Bytes?) {
  let s1 = match f1 {
    Some(f) => @core.canonical_field(f)
    None => -1
  }
  let s2 = match f2 {
    Some(f) => @core.canonical_field(f)
    None => -1
  }
  let mut v1 : Bytes? = None
  let mut v2 : Bytes? = None
  for pair in pairs {
    let lit1 = match f1 {
      Some(f) => ctx_bytes_eq_ci(pair.0, f)
      None => false
    }
    let lit2 = match f2 {
      Some(f) => ctx_bytes_eq_ci(pair.0, f)
      None => false
    }
    if lit1 {
      v1 = Some(pair.1)
    }
    if lit2 {
      v2 = Some(pair.1)
    }
    // Only pay for canonicalization when the literal spelling missed and the
    // target has a slot (alias/container-prefixed names); exact spellings
    // never reach this branch.
    let need_slot1 = !lit1 && s1 >= 0
    let need_slot2 = !lit2 && s2 >= 0
    if need_slot1 || need_slot2 {
      let p_slot = @core.canonical_field(pair.0)
      if need_slot1 && p_slot >= 0 && p_slot == s1 {
        v1 = Some(pair.1)
      }
      if need_slot2 && p_slot >= 0 && p_slot == s2 {
        v2 = Some(pair.1)
      }
    }
  }
  (v1, v2)
}

///|
/// Whether `data[start, end)` equals `f` ASCII-case-insensitively, without
/// copying the slice (the hot compare inside the KV fast path).
fn ctx_range_eq_ci(data : Bytes, start : Int32, end : Int32, f : Bytes) -> Bool {
  if end - start != f.length() {
    return false
  }
  let mut i = 0
  while start + i < end {
    let a = data.at(start + i).to_int()
    let b = f.at(i).to_int()
    let la = if a >= 65 && a <= 90 { a + 32 } else { a }
    let lb = if b >= 65 && b <= 90 { b + 32 } else { b }
    if la != lb {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Fast KV extraction for `aggregate` (5.1): `ctx_value_fields` allocated a
/// copied slice for every key and value of every record (8 slices for the
/// common 4-field line) before the extractor walked them. This scan walks the
/// same logfmt segments in place, compares names without copying, and slices
/// only the values that actually match. JSON values, brace-carrying values
/// and quoted values fall back to the general flattener (`true`), so no shape
/// changes meaning. A name whose exact spelling missed still resolves through
/// its canonical slot (alias/container-prefixed names), slice-copying only
/// that small name. The last matching segment wins, same as the pair walk.
fn ctx_scan_kv_two(
  value : Bytes,
  f1 : Bytes?,
  f2 : Bytes?,
  slot1 : Int32,
  slot2 : Int32,
) -> (Bytes?, Bytes?, Bool) {
  if @core.bytes_contains(value, b"{") {
    return (None, None, true)
  }
  let n = value.length()
  let mut v1 : Bytes? = None
  let mut v2 : Bytes? = None
  let mut seg_start = 0
  let mut i = 0
  let mut in_quotes = false
  while i <= n {
    let mut boundary = false
    if i == n {
      boundary = true
    } else {
      let c = value.at(i).to_int()
      if c == 92 && i + 1 < n && value.at(i + 1).to_int() == 34 {
        i = i + 2
        continue
      } else if c == 34 {
        in_quotes = !in_quotes
      } else if !in_quotes && c == 32 {
        boundary = true
      }
    }
    if boundary {
      if i > seg_start {
        let mut eq = seg_start
        while eq < i && value.at(eq).to_int() != 61 {
          eq = eq + 1
        }
        if eq < i {
          let vs = eq + 1
          // Quoted values need the unquote/escape path of the general parser.
          if vs < i &&
            (value.at(vs).to_int() == 34 || value.at(i - 1).to_int() == 34) {
            return (None, None, true)
          }
          let m1 = match f1 {
            Some(f) =>
              if ctx_range_eq_ci(value, seg_start, eq, f) {
                true
              } else if slot1 >= 0 {
                let ps = @core.canonical_field(
                  @core.slice(value, seg_start, eq),
                )
                ps >= 0 && ps == slot1
              } else {
                false
              }
            None => false
          }
          let m2 = match f2 {
            Some(f) =>
              if ctx_range_eq_ci(value, seg_start, eq, f) {
                true
              } else if slot2 >= 0 {
                let ps = @core.canonical_field(
                  @core.slice(value, seg_start, eq),
                )
                ps >= 0 && ps == slot2
              } else {
                false
              }
            None => false
          }
          if m1 {
            v1 = Some(@core.slice(value, vs, i))
          }
          if m2 {
            v2 = Some(@core.slice(value, vs, i))
          }
        }
      }
      seg_start = i + 1
      if i == n {
        break
      }
    }
    i = i + 1
  }
  (v1, v2, false)
}

///|
/// Extract the first matching correlation field from a record value. KV pairs
/// are scanned first; JSON-object values are flattened (2.1) only then, so
/// `{"trace_id":"t9"}` works for `--trace-id auto` without a schema.
fn ctx_field_value(value : Bytes, names : Array[Bytes]) -> Bytes? {
  ctx_field_from_pairs(ctx_value_fields(value), names)
}

///|
/// Mask/enrichment decoration for the direct write paths (`put` and
/// `put-batch`). `ingest`/`http` already merged the directory MASK/META
/// policies; leaving the direct writers untouched let `put key "token=..."`
/// land the secret in clear even with `mask-policy on` (2.4).
struct WriteDecoration {
  mask_on : Bool
  mask_fields : Array[Bytes]
  meta : Bytes?
}

///|
fn load_write_decoration(
  dir : String,
  mask_flag : Bool,
  mask_fields_str : String?,
  meta_str : String?,
) -> WriteDecoration raise @io.IoError {
  let (pol_on, pol_fields) = load_mask_policy(dir)
  let fields : Array[Bytes] = []
  for b in pol_fields {
    fields.push(b)
  }
  match mask_fields_str {
    Some(s) =>
      for b in csv_to_bytes_list(s) {
        fields.push(b)
      }
    None => ()
  }
  let meta = match meta_str {
    Some(s) => Some(parse_meta_pairs(s))
    None => load_meta_policy(dir)
  }
  { mask_on: pol_on || mask_flag, mask_fields: fields, meta, }
}

///|
fn decorate_value(v : Bytes, d : WriteDecoration) -> Bytes {
  let masked = if d.mask_on {
    @core.mask_sensitive(v, d.mask_fields)
  } else {
    v
  }
  match d.meta {
    Some(m) => if masked.length() == 0 { m } else { masked + b" " + m }
    None => masked
  }
}

///|
fn cmd_put(
  dir : String,
  key : String,
  value : String,
  ts : String?,
  idempotent : Bool,
  dedup_id : String?,
  partition : Int64,
  decoration : WriteDecoration,
) -> Unit raise @io.IoError {
  let timestamp = match ts {
    Some(s) =>
      // Plain integers stay epoch milliseconds; ISO-8601 accepted too
      // (3.1 fifth round — the scan family and prune-before already do).
      @string.parse_int64(s) catch {
        _ => {
          let ms = @core.parse_iso8601_ms(@utf8.encode(s), -1L)
          if ms < 0 {
            raise @io.IoError::Invalid("invalid timestamp: " + s)
          }
          ms
        }
      }
    None => now_ms()
  }
  let uid : Bytes? = match dedup_id {
    Some(s) => {
      let u = @utf8.encode(s)
      if !dedup_uid_ok(u) {
        raise @io.IoError::Invalid("dedup id contains a tab/newline")
      }
      Some(u)
    }
    None => None
  }
  run_locked(dir, true, () => {
    let rule = active_quota_rule(dir)
    let kb = @utf8.encode(key)
    require_scope(dir, "put", kb)
    let vb0 = decorate_value(@utf8.encode(value), decoration)
    let vb = match uid {
      Some(u) => dedup_attach_uid(vb0, u)
      None => vb0
    }
    let incoming : Int64 = (kb.length() + vb.length()).to_int64()
    match quota_write_error(dir, rule, incoming) {
      Some(msg) => raise @io.IoError::Invalid(msg)
      None => ()
    }
    let log = open_log(dir, partition~)
    let seen = match uid {
      Some(_) => Some(load_dedup_locked(dir, log))
      None => None
    }
    let dup = match (seen, uid) {
      (Some(s), Some(u)) => s.contains(u)
      _ => false
    }
    if dup {
      println("skipped (duplicate id)")
    } else {
      let (added, off) = if idempotent {
        log.append_idempotent(kb, vb, timestamp)
      } else {
        let off = log.append(kb, vb, timestamp)
        (true, off)
      }
      if added {
        match (seen, uid) {
          (Some(s), Some(u)) => {
            s.set(u, true)
            dedup_append_entries(dir, [(off, u)])
          }
          _ => ()
        }
        quota_record_write(dir, rule, incoming)
        quota_charge_storage_keys(dir, [(kb, incoming)])
        println("offset " + off.to_string())
        @backend_native.flush_meta(dir, log)
      } else {
        println("skipped " + off.to_string() + " (duplicate)")
      }
    }
    close_log(log)
  })
}

///|
/// Append `value` for `key` only when the current live value equals
/// `expected`; pass `-` to require that the key does not exist yet.
fn cmd_put_if(
  dir : String,
  key : String,
  expected : String,
  value : String,
) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let rule = active_quota_rule(dir)
    let kb = @utf8.encode(key)
    require_scope(dir, "put-if", kb)
    let vb = @utf8.encode(value)
    let incoming : Int64 = (kb.length() + vb.length()).to_int64()
    match quota_write_error(dir, rule, incoming) {
      Some(msg) => raise @io.IoError::Invalid(msg)
      None => ()
    }
    let log = open_log(dir)
    let expected_bytes : Bytes? = if expected == "-" {
      (None : Bytes?)
    } else {
      Some(@utf8.encode(expected))
    }
    let result = log.compare_and_swap(kb, expected_bytes, vb, now_ms())
    match result {
      Some(off) => {
        quota_record_write(dir, rule, incoming)
        println("offset " + off.to_string())
      }
      None => println("condition not met")
    }
    @backend_native.flush_meta(dir, log)
    close_log(log)
  })
}

///|
/// Append several key/value pairs passed as `<k1> <v1> <k2> <v2> ...`.
fn cmd_put_batch(
  dir : String,
  args : Array[String],
  batch_id : String?,
  decoration : WriteDecoration,
) -> Unit raise @io.IoError {
  let n = args.length()
  run_locked(dir, true, () => {
    // 1.4 批次号: a confirmed batch id is replayed as a no-op; an unconfirmed
    // one is recorded only after the batch is written, so a quota/scope
    // failure lets the client retry the whole batch safely. The key is
    // namespaced by the role bound to MOONLOG_TOKEN, matching the HTTP server,
    // so two tenants may use the same client-side batch id.
    let ids = load_batch_ids(dir)
    let batch_scope = active_role_name(dir)
    let batch_id_key : String? = match batch_id {
      Some(bid) => {
        if !valid_batch_id(bid) {
          raise @io.IoError::Invalid(
            "invalid batch id: non-empty, <= 256 bytes, no newline/tab",
          )
        }
        let key = batch_key(batch_scope, bid)
        if ids.get(key) is Some(_) {
          println(
            "skipped batch " + bid + " (duplicate-batch, nothing written)",
          )
          return
        }
        Some(key)
      }
      None => None
    }
    let rule = active_quota_rule(dir)
    let recs : Array[(Bytes, Bytes, Int64)] = []
    let mut incoming : Int64 = 0
    let mut i = 3
    while i < n {
      if args[i] == "--batch-id" && i + 1 < n {
        i = i + 2
      } else if args[i] == "--mask" {
        i = i + 1
      } else if (args[i] == "--mask-fields" || args[i] == "--meta") && i + 1 < n {
        i = i + 2
      } else if i + 1 >= n {
        raise @io.IoError::Invalid("put-batch needs key/value pairs")
      } else {
        let kb = @utf8.encode(args[i])
        require_scope(dir, "put-batch", kb)
        let vb = decorate_value(@utf8.encode(args[i + 1]), decoration)
        incoming = incoming + (kb.length() + vb.length()).to_int64()
        recs.push((kb, vb, now_ms()))
        i = i + 2
      }
    }
    match quota_write_error(dir, rule, incoming) {
      Some(msg) => raise @io.IoError::Invalid(msg)
      None => ()
    }
    let log = open_log_sync(dir, load_partition_policy(dir), batch_entry_sync())
    let offsets = log.append_batch(recs)
    quota_record_write(dir, rule, incoming)
    let charge : Array[(Bytes, Int64)] = []
    for r in recs {
      charge.push((r.0, (r.0.length() + r.1.length()).to_int64()))
    }
    quota_charge_storage_keys(dir, charge)
    match batch_id_key {
      Some(key) => record_batch_id(dir, ids, key)
      None => ()
    }
    for off in offsets {
      println("offset " + off.to_string())
    }
    @backend_native.flush_meta(dir, log)
    close_log(log)
  })
}

///|
fn cmd_delete(dir : String, key : String) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let kb = @utf8.encode(key)
    require_scope(dir, "delete", kb)
    let log = open_log(dir)
    let off = log.delete(kb, now_ms())
    println("offset " + off.to_string())
    @backend_native.flush_meta(dir, log)
    close_log(log)
  })
}

///|
fn cmd_get(dir : String, offset : String) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let off = parse_offset(offset)
    match log.get(off) {
      Some(rec) => {
        require_scope(dir, "get", rec.key)
        print_record(rec)
      }
      None => println("not found")
    }
    close_log(log)
  })
}

///|
fn cmd_scan(
  dir : String,
  from : String?,
  to : String?,
  since : String?,
  until : String?,
  require_time : Bool,
  timeout : String?,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  let (lo_ts, hi_ts) = scan_time_bounds(
    "scan", since, until, require_time, false,
  )
  let qg = scan_query_guard(dir, timeout)
  let sg : ScanGuard = { qg, seen: 0, win_bytes: 0, abort: None, }
  run_read_snapshot(dir, log => {
    let lo = match from {
      Some(s) => parse_offset(s)
      None => (0 : UInt64)
    }
    let hi = match to {
      Some(s) => parse_offset(s)
      None => log.next_offset()
    }
    let mut count = 0
    // 4.3: with time bounds over the whole offset range, walk by time so
    // segments outside the window are skipped without decoding (pushdown).
    let full_offset = from is None && to is None
    let ts_bounded = lo_ts > 0 || hi_ts < TS_MAX
    if full_offset && ts_bounded {
      log.for_each_time_range(lo_ts, hi_ts, rec => {
        if !scope_allows_key(scope, rec.key) {
          return true
        }
        if !sg.tick(rec.key.length(), rec.value.length()) {
          return false
        }
        print_record(rec)
        count = count + 1
        true
      })
    } else {
      log.for_each_while(lo, hi, rec => {
        if !scope_allows_key(scope, rec.key) {
          return true
        }
        if !scan_ts_allows(rec.timestamp, lo_ts, hi_ts) {
          return true
        }
        if !sg.tick(rec.key.length(), rec.value.length()) {
          return false
        }
        print_record(rec)
        count = count + 1
        true
      })
    }
    sg.raise_if_aborted()
    println("(" + count.to_string() + " records)")
  })
}

///|
/// List the latest live record for every key starting with `prefix`, sorted
/// by key. Forced time range (4.3): without `--since` the listing degrades to
/// the default window; `--require-time` rejects the unbounded form and
/// `--since 0` lists every live key regardless of age.
fn cmd_scan_prefix(
  dir : String,
  prefix : String,
  since : String?,
  until : String?,
  require_time : Bool,
  timeout : String?,
) -> Unit raise @io.IoError {
  let (lo_ts, hi_ts) = scan_time_bounds(
    "scan-prefix", since, until, require_time, false,
  )
  let qg = scan_query_guard(dir, timeout)
  let sg : ScanGuard = { qg, seen: 0, win_bytes: 0, abort: None, }
  run_read_snapshot(dir, log => {
    let scope = active_scope(dir)
    let recs = log.scan_prefix(@utf8.encode(prefix))
    let mut count = 0
    for rec in recs {
      if !scope_allows_key(scope, rec.key) {
        continue
      }
      if !scan_ts_allows(rec.timestamp, lo_ts, hi_ts) {
        continue
      }
      if !sg.tick(rec.key.length(), rec.value.length()) {
        break
      }
      print_record(rec)
      count = count + 1
    }
    sg.raise_if_aborted()
    println("(" + count.to_string() + " records)")
  })
}

///|
/// List the latest live record for every key in the half-open range `[lo, hi)`,
/// sorted by key. When `hi` is omitted the range is unbounded above. Forced
/// time range (4.3) applies on top of the key range via `--since/--until`.
fn cmd_scan_range(
  dir : String,
  lo : String,
  hi : String?,
  since : String?,
  until : String?,
  require_time : Bool,
  timeout : String?,
) -> Unit raise @io.IoError {
  let hi_bytes = match hi {
    Some(s) => @utf8.encode(s)
    None => (b"" : Bytes)
  }
  let (lo_ts, hi_ts) = scan_time_bounds(
    "scan-range", since, until, require_time, false,
  )
  let qg = scan_query_guard(dir, timeout)
  let sg : ScanGuard = { qg, seen: 0, win_bytes: 0, abort: None, }
  run_read_snapshot(dir, log => {
    let scope = active_scope(dir)
    let recs = log.scan_key_range(@utf8.encode(lo), hi_bytes)
    let mut count = 0
    for rec in recs {
      if !scope_allows_key(scope, rec.key) {
        continue
      }
      if !scan_ts_allows(rec.timestamp, lo_ts, hi_ts) {
        continue
      }
      if !sg.tick(rec.key.length(), rec.value.length()) {
        break
      }
      print_record(rec)
      count = count + 1
    }
    sg.raise_if_aborted()
    println("(" + count.to_string() + " records)")
  })
}

///|
/// List records whose timestamp lies in `[lo, hi)`.
fn cmd_scan_time(
  dir : String,
  lo : String,
  hi : String,
  timeout : String?,
) -> Unit raise @io.IoError {
  // Plain integers stay epoch milliseconds (the historical form, negative
  // values included); anything else falls back to the 2.3 ISO-8601 parser so
  // a window can be given in the same shape the records display — including
  // zone offsets (`2026-11-25T17:00:00+08:00`).
  let lo_ts = @string.parse_int64(lo) catch {
    _ => {
      let ms = @core.parse_iso8601_ms(@utf8.encode(lo), -1L)
      if ms < 0 {
        raise @io.IoError::Invalid("invalid timestamp: " + lo)
      }
      ms
    }
  }
  let hi_ts = @string.parse_int64(hi) catch {
    _ => {
      let ms = @core.parse_iso8601_ms(@utf8.encode(hi), -1L)
      if ms < 0 {
        raise @io.IoError::Invalid("invalid timestamp: " + hi)
      }
      ms
    }
  }
  assert_time_window("scan-time", lo_ts, hi_ts)
  let qg = scan_query_guard(dir, timeout)
  let sg : ScanGuard = { qg, seen: 0, win_bytes: 0, abort: None, }
  run_read_snapshot(dir, log => {
    let scope = active_scope(dir)
    let mut count = 0
    log.for_each_time_range(lo_ts, hi_ts, rec => {
      if !scope_allows_key(scope, rec.key) {
        return true
      }
      if !sg.tick(rec.key.length(), rec.value.length()) {
        return false
      }
      print_record(rec)
      count = count + 1
      true
    })
    sg.raise_if_aborted()
    println("(" + count.to_string() + " records)")
  })
}

///|
/// List the most recent `n` records in append order, streamed. Shares the
/// 4.6 scan protection (slot, timeout, budget, snapshot read) — a huge `n`
/// is a full-table scan in disguise.
fn cmd_tail(
  dir : String,
  n : String,
  timeout : String?,
) -> Unit raise @io.IoError {
  let count_req = parse_count(n)
  let qg = scan_query_guard(dir, timeout)
  let sg : ScanGuard = { qg, seen: 0, win_bytes: 0, abort: None, }
  run_read_snapshot(dir, log => {
    let total = log.next_offset()
    let un = count_req.to_uint64()
    let from = if total > un { total - un } else { (0 : UInt64) }
    let scope = active_scope(dir)
    let mut count = 0
    log.for_each_while(from, total, rec => {
      if !scope_allows_key(scope, rec.key) {
        return true
      }
      if !sg.tick(rec.key.length(), rec.value.length()) {
        return false
      }
      print_record(rec)
      count = count + 1
      true
    })
    sg.raise_if_aborted()
    println("(" + count.to_string() + " records)")
  })
}

///|
fn cmd_recover(dir : String) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let log = open_log(dir)
    println(
      "records " +
      log.count().to_string() +
      " segments " +
      log.segment_count().to_string() +
      " next_offset " +
      log.next_offset().to_string(),
    )
    close_log(log)
  })
}

///|
/// One partition bucket in the `partitions` view.
struct PartitionStat {
  mut segments : Int32
  mut records : Int32
  mut bytes : Int64
  mut min_ts : Int64
  mut max_ts : Int64
}

///|
/// Time-partition view (3.1): group segments by the time bucket of their
/// first record at `--unit day|hour` granularity and report each partition's
/// segment/record/byte totals and UTC span. Retention (prune-before /
/// prune-expired) drops whole segments, so with partitioned writes a bucket
/// can be discarded as a unit; the prune only touches the dropped files and
/// readers on the shared lock are never blocked by it.

///|
/// Show or set the directory-level partition policy (`PARTITION`). With no
/// unit it prints the current policy; `day|hour|off` persists it so later
/// write commands roll partitions without repeating `--partition`.
fn cmd_partition_policy(
  dir : String,
  unit : String?,
  roll_size : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  match unit {
    Some(u) => {
      if u != "day" && u != "hour" && u != "off" {
        raise @io.IoError::Invalid(
          "invalid partition: " + u + " (day|hour|off)",
        )
      }
      save_partition_policy(dir, u, requested_roll_size(roll_size))
    }
    None =>
      // Unit stays as persisted; an explicit --roll-size still updates it.
      match roll_size {
        Some(_) => {
          let u = partition_unit_name(load_partition_policy(dir))
          save_partition_policy(dir, u, requested_roll_size(roll_size))
        }
        None => ()
      }
  }
  let name = partition_unit_name(load_partition_policy(dir))
  let roll = effective_roll_size(dir)
  if json {
    println(
      "{\"partition\":\"" + name + "\",\"roll_size\":" + roll.to_string() + "}",
    )
  } else {
    println(
      "partition: " +
      name +
      ", roll-size " +
      roll.to_string() +
      " bytes (dir " +
      dir +
      ")",
    )
  }
}

///|
/// Parse an explicit `--roll-size <bytes>` (positive integer). Returns 0 to
/// keep the persisted/default size.
fn requested_roll_size(s : String?) -> Int64 raise @io.IoError {
  match s {
    Some(v) => {
      let n = @string.parse_int64(v) catch {
        _ => raise @io.IoError::Invalid("invalid roll-size: " + v)
      }
      if n <= 0 {
        raise @io.IoError::Invalid("invalid roll-size: " + v + " (must be > 0)")
      }
      n
    }
    None => 0
  }
}

///|
fn cmd_partitions(
  dir : String,
  unit : String,
  json : Bool,
) -> Unit raise @io.IoError {
  let unit_ms = match unit {
    "day" => (86_400_000 : Int64)
    "hour" => (3_600_000 : Int64)
    _ => raise @io.IoError::Invalid("invalid unit: " + unit + " (day|hour)")
  }
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let parts : Array[(Int64, PartitionStat)] = []
    for seg in log.segments {
      let first = seg.get(seg.base_offset) catch { _ => None }
      match first {
        Some(rec) => {
          let b = @log.time_bucket(rec.timestamp, unit_ms)
          let last = seg.get(seg.next_offset - (1 : UInt64)) catch { _ => None }
          let mut p_max = rec.timestamp
          match last {
            Some(l) => p_max = l.timestamp
            None => ()
          }
          let mut stat : PartitionStat? = None
          for pair in parts {
            if pair.0 == b {
              stat = Some(pair.1)
            }
          }
          match stat {
            Some(p) => {
              p.segments = p.segments + 1
              p.records = p.records + seg.record_count
              p.bytes = p.bytes + seg.size
              if rec.timestamp < p.min_ts {
                p.min_ts = rec.timestamp
              }
              if p_max > p.max_ts {
                p.max_ts = p_max
              }
            }
            None =>
              parts.push(
                (
                  b,
                  {
                    segments: 1,
                    records: seg.record_count,
                    bytes: seg.size,
                    min_ts: rec.timestamp,
                    max_ts: p_max,
                  },
                ),
              )
          }
        }
        None => ()
      }
    }
    parts
    .mut_view()
    .sort_by(fn(a, c) {
      let d = a.0.compare(c.0)
      if d < 0 {
        -1
      } else if d > 0 {
        1
      } else {
        0
      }
    })
    let label = fn(ms : Int64) -> String {
      @core.format_utc(ms, if unit == "day" { "day" } else { "hour" })
    }
    if json {
      let out = StringBuilder()
      out.write_string(
        "{\"unit\":\"" +
        unit +
        "\",\"policy\":\"" +
        partition_unit_name(load_partition_policy(dir)) +
        "\",\"partitions\":[",
      )
      let mut first_p = true
      for pair in parts {
        let (b, p) = pair
        if !first_p {
          out.write_string(",")
        }
        first_p = false
        out.write_string(
          "{\"bucket\":\"" +
          label(b) +
          "\",\"start_ms\":" +
          b.to_string() +
          ",\"segments\":" +
          p.segments.to_string() +
          ",\"records\":" +
          p.records.to_string() +
          ",\"bytes\":" +
          p.bytes.to_string() +
          ",\"min_ts\":" +
          p.min_ts.to_string() +
          ",\"max_ts\":" +
          p.max_ts.to_string() +
          "}",
        )
      }
      out.write_string("]}")
      println(out.to_string())
    } else {
      for pair in parts {
        let (b, p) = pair
        println(
          label(b) +
          "  segments=" +
          p.segments.to_string() +
          " records=" +
          p.records.to_string() +
          " bytes=" +
          p.bytes.to_string() +
          "  span=" +
          @core.format_utc(p.min_ts, "minute") +
          ".." +
          @core.format_utc(p.max_ts, "minute"),
        )
      }
      println(
        "(" +
        parts.length().to_string() +
        " partitions, unit " +
        unit +
        ", policy " +
        partition_unit_name(load_partition_policy(dir)) +
        ")",
      )
    }
    close_log(log)
  })
}

///|
/// Print per-segment statistics: total counts plus one line per segment,
/// including per-segment and total compression sizes (`bytes` is the logical
/// record size, `disk` what the segment occupies on disk). With a second
/// argument of `json`, emit the same information as JSON.

///|
/// Parse a sample file with the same field extractors used by ingest and
/// report per-line extraction plus an accuracy summary. Read-only: use it to
/// validate `--format json|kv|template` and a template before wiring a source.
fn cmd_parse_check(
  file : String,
  format : String,
  template : String?,
  sample_n : Int32,
  as_json : Bool,
  schema : Bool,
  expects : Array[String],
) -> Unit raise @io.IoError {
  if format != "lines" &&
    format != "kv" &&
    format != "json" &&
    format != "template" {
    raise @io.IoError::Invalid(
      "invalid format: " + format + " (lines|kv|json|template)",
    )
  }
  // Compile `--expect name[=value]` specs into byte pairs.
  let expect_names : Array[Bytes] = []
  let expect_vals : Array[Bytes?] = []
  for spec in expects {
    let b = @utf8.encode(spec)
    let mut eq = -1
    let mut j = 0
    while j < b.length() {
      if b.at(j).to_int() == 61 {
        eq = j
        break
      }
      j = j + 1
    }
    if eq < 0 {
      expect_names.push(b)
      expect_vals.push(None)
    } else {
      expect_names.push(@core.slice(b, 0, eq))
      expect_vals.push(Some(@core.slice(b, eq + 1, b.length())))
    }
  }
  let tpl = match template {
    Some(s) => @utf8.encode(s)
    None => b""
  }
  if format == "template" && tpl.length() == 0 {
    raise @io.IoError::Invalid("template format requires --template")
  }
  if !@backend_native.file_exists(file) {
    raise @io.IoError::Invalid("file not found: " + file)
  }
  let data = @backend_native.read_file(file)
  let (rows, _) = split_complete_lines(data, true)
  let mut parsed = 0
  let mut failed = 0
  let mut fields_total = 0
  let mut empty_fields = 0
  let mut schema_present = 0
  let mut expect_total = 0
  let mut expect_ok = 0
  let mismatch_samples : Array[String] = []
  let mismatch_json : Array[String] = []
  let samples : Array[String] = []
  let json_samples : Array[String] = []
  let mut i = 0
  while i < rows.length() {
    let line = rows[i]
    let mut ok = true
    let mut fields : Array[(Bytes, Bytes)] = []
    if format == "json" {
      let maybe : Array[(Bytes, Bytes)]? = Some(@core.json_object_fields(line)) catch {
        _ => None
      }
      match maybe {
        Some(f) => fields = f
        None => ok = false
      }
    } else if format == "template" {
      match @core.parse_by_template(line, tpl) {
        Some(f) => fields = f
        None => ok = false
      }
    } else if format == "kv" {
      fields = @core.parse_kv_pairs(line)
    } else if format == "lines" {
      // lines stays parse-ok for plain text, but kv-shaped lines (journald
      // records, `level=... message=...`) still expose their fields so
      // --schema can report the canonical six for them; a leading timestamp
      // token (RFC 3164 / CRI) fills in when the kv pairs carry no ts.
      fields = @core.parse_kv_pairs(line)
      if schema {
        push_line_head_ts(line, fields)
      }
    }
    if ok {
      parsed = parsed + 1
    } else {
      failed = failed + 1
    }
    if schema {
      // The fallback anchors yearless timestamps (RFC 3164 `Nov 25 10:00:00`
      // infers the year from it), so a real now beats the placeholder zero.
      let sf = @core.schema_from_fields(fields, now_ms())
      let norm : Array[(Bytes, Bytes)] = []
      match sf.ts {
        Some(t) => norm.push((b"ts", @utf8.encode(t.to_string())))
        None => ()
      }
      match sf.level {
        Some(v) => norm.push((b"level", v))
        None => ()
      }
      match sf.service {
        Some(v) => norm.push((b"service", v))
        None => ()
      }
      match sf.host {
        Some(v) => norm.push((b"host", v))
        None => ()
      }
      match sf.trace_id {
        Some(v) => norm.push((b"trace_id", v))
        None => ()
      }
      match sf.message {
        Some(v) => norm.push((b"message", v))
        None => ()
      }
      fields = norm
      schema_present = schema_present + norm.length()
    }
    // Per-value accuracy (--expect): parsed/field-count alone cannot catch a
    // template that splits the line at the wrong place.
    let mut k = 0
    while k < expect_names.length() {
      expect_total = expect_total + 1
      let name = expect_names[k]
      let want = expect_vals[k]
      let mut actual : Bytes? = None
      for pair in fields {
        if pair.0 == name {
          actual = Some(pair.1)
        }
      }
      let pass = match (actual, want) {
        (Some(a), Some(w)) => a == w
        (Some(a), None) => a.length() > 0
        (None, _) => false
      }
      if pass {
        expect_ok = expect_ok + 1
      } else if mismatch_samples.length() < 5 {
        let a_text = match actual {
          Some(a) => @utf8.decode(a) catch { _ => "" }
          None => "<missing>"
        }
        let w_text = match want {
          Some(w) => @utf8.decode(w) catch { _ => "" }
          None => "<non-empty>"
        }
        mismatch_samples.push(
          "line " +
          (i + 1).to_string() +
          ": " +
          (@utf8.decode(name) catch { _ => "" }) +
          " expected " +
          w_text +
          " got " +
          a_text,
        )
        mismatch_json.push(
          "{\"line\":" +
          (i + 1).to_string() +
          ",\"field\":\"" +
          json_escape_str(@utf8.decode(name) catch { _ => "" }) +
          "\",\"expected\":\"" +
          json_escape_str(w_text) +
          "\",\"actual\":\"" +
          json_escape_str(a_text) +
          "\"}",
        )
      }
      k = k + 1
    }
    fields_total = fields_total + fields.length()
    for pair in fields {
      if pair.1.length() == 0 {
        empty_fields = empty_fields + 1
      }
    }
    if samples.length() < sample_n {
      let mut text = "line " + (i + 1).to_string() + ": "
      if !ok {
        text = text + "<unparsed>"
      } else if fields.length() == 0 {
        text = text + "<no fields>"
      } else {
        let mut first = true
        for pair in fields {
          if !first {
            text = text + " "
          }
          first = false
          text = text +
            (@utf8.decode(pair.0) catch { _ => "" }) +
            "=" +
            (@utf8.decode(pair.1) catch { _ => "" })
        }
      }
      samples.push(text)
      let mut js = "{\"line\":" +
        (i + 1).to_string() +
        ",\"ok\":" +
        (if ok { "true" } else { "false" }) +
        ",\"fields\":["
      let mut first_field = true
      for pair in fields {
        if !first_field {
          js = js + ","
        }
        first_field = false
        js = js +
          "[\"" +
          json_escape_str(@utf8.decode(pair.0) catch { _ => "" }) +
          "\",\"" +
          json_escape_str(@utf8.decode(pair.1) catch { _ => "" }) +
          "\"]"
      }
      js = js + "]}"
      json_samples.push(js)
    }
    i = i + 1
  }
  let pct = if rows.length() == 0 { 100 } else { parsed * 100 / rows.length() }
  let expect_pct = if expect_total == 0 {
    100
  } else {
    expect_ok * 100 / expect_total
  }
  let mut expect_json = ""
  if expect_names.length() > 0 {
    let mut mj = ""
    let mut mfirst = true
    for m in mismatch_json {
      if !mfirst {
        mj = mj + ","
      }
      mfirst = false
      mj = mj + m
    }
    expect_json = ",\"expect_total\":" +
      expect_total.to_string() +
      ",\"expect_ok\":" +
      expect_ok.to_string() +
      ",\"expect_accuracy_pct\":" +
      expect_pct.to_string() +
      ",\"mismatches\":[" +
      mj +
      "]"
  }
  if as_json {
    let mut out = "{\"lines\":" +
      rows.length().to_string() +
      ",\"parsed\":" +
      parsed.to_string() +
      ",\"failed\":" +
      failed.to_string() +
      ",\"accuracy_pct\":" +
      pct.to_string() +
      ",\"fields\":" +
      fields_total.to_string() +
      ",\"empty_fields\":" +
      empty_fields.to_string() +
      (if schema {
        ",\"schema_fields\":" + schema_present.to_string()
      } else {
        ""
      }) +
      expect_json +
      ",\"samples\":["
    let mut first = true
    for s in json_samples {
      if !first {
        out = out + ","
      }
      first = false
      out = out + s
    }
    out = out + "]}"
    println(out)
  } else {
    println(
      "parse-check: " +
      rows.length().to_string() +
      " lines, " +
      parsed.to_string() +
      " parsed (" +
      pct.to_string() +
      "%), " +
      failed.to_string() +
      " failed, " +
      fields_total.to_string() +
      " fields, " +
      empty_fields.to_string() +
      " empty" +
      (if schema {
        ", schema " + schema_present.to_string() + " fields"
      } else {
        ""
      }),
    )
    if expect_names.length() > 0 {
      println(
        "expect: " +
        expect_ok.to_string() +
        "/" +
        expect_total.to_string() +
        " (" +
        expect_pct.to_string() +
        "%)",
      )
      for m in mismatch_samples {
        println("  " + m)
      }
    }
    for s in samples {
      println(s)
    }
  }
}

///|
fn cmd_stats(dir : String, json : Bool) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let detail = log.segment_summaries()
    // Tier classification (3.6 third round): a segment whose data file also
    // exists in the configured cold-dir has been moved there (the main-path
    // file is a symlink), a compressed segment still on hot storage is warm,
    // and the active uncompressed tail is hot. Without a TIER policy the
    // breakdown degrades to hot/warm only.
    let (cold_dir, _) = load_tier_policy(dir)
    let mut raw_total : Int64 = 0
    let mut disk_total : Int64 = 0
    let mut hot_bytes : Int64 = 0
    let mut warm_bytes : Int64 = 0
    let mut cold_bytes : Int64 = 0
    let mut hot_segs = 0
    let mut warm_segs = 0
    let mut cold_segs = 0
    let actual_disk : Array[Int64] = []
    let tiers : Array[String] = []
    for seg in detail {
      raw_total = raw_total + seg.bytes
      // Use the real file size (following cold-tier symlinks): a compressed
      // segment's `reader.length()` is its logical size, which would hide the
      // compression gain in `stats`.
      let d = @backend_native.file_size(
        dir + "/" + @segment.segment_file_name(seg.base_offset),
      )
      actual_disk.push(d)
      disk_total = disk_total + d
      let in_cold = @backend_native.is_symlink(
        dir + "/" + @segment.segment_file_name(seg.base_offset),
      )
      let tier = if in_cold {
        cold_segs = cold_segs + 1
        cold_bytes = cold_bytes + d
        "cold"
      } else if seg.compressed {
        warm_segs = warm_segs + 1
        warm_bytes = warm_bytes + d
        "warm"
      } else {
        hot_segs = hot_segs + 1
        hot_bytes = hot_bytes + d
        "hot"
      }
      tiers.push(tier)
    }
    if json {
      let mut s = "{\"records\":" +
        log.count().to_string() +
        ",\"segments\":" +
        log.segment_count().to_string() +
        ",\"next_offset\":" +
        log.next_offset().to_string() +
        ",\"raw_bytes\":" +
        raw_total.to_string() +
        ",\"disk_bytes\":" +
        disk_total.to_string() +
        ",\"tiers\":{\"hot\":{\"segments\":" +
        hot_segs.to_string() +
        ",\"bytes\":" +
        hot_bytes.to_string() +
        "},\"warm\":{\"segments\":" +
        warm_segs.to_string() +
        ",\"bytes\":" +
        warm_bytes.to_string() +
        "},\"cold\":{\"segments\":" +
        cold_segs.to_string() +
        ",\"bytes\":" +
        cold_bytes.to_string() +
        "}},\"detail\":["
      let mut first = true
      let mut i = 0
      while i < detail.length() {
        let seg = detail[i]
        if !first {
          s = s + ","
        }
        first = false
        s = s +
          "{\"base\":" +
          seg.base_offset.to_string() +
          ",\"records\":" +
          seg.records.to_string() +
          ",\"bytes\":" +
          seg.bytes.to_string() +
          ",\"disk_bytes\":" +
          actual_disk[i].to_string() +
          ",\"compressed\":" +
          (if seg.compressed { "true" } else { "false" }) +
          ",\"tier\":\"" +
          tiers[i] +
          "\""
        if seg.has_span {
          s = s +
            ",\"min_ts\":" +
            seg.min_ts.to_string() +
            ",\"max_ts\":" +
            seg.max_ts.to_string()
        }
        s = s + "}"
        i = i + 1
      }
      println(s + "]}")
    } else {
      println("records " + log.count().to_string())
      println("segments " + log.segment_count().to_string())
      println("next_offset " + log.next_offset().to_string())
      println("raw_bytes " + raw_total.to_string())
      println("disk_bytes " + disk_total.to_string())
      println(
        "tiers hot=" +
        hot_segs.to_string() +
        "seg/" +
        hot_bytes.to_string() +
        "B warm=" +
        warm_segs.to_string() +
        "seg/" +
        warm_bytes.to_string() +
        "B cold=" +
        cold_segs.to_string() +
        "seg/" +
        cold_bytes.to_string() +
        "B",
      )
      let mut i = 0
      while i < detail.length() {
        let seg = detail[i]
        println(
          "seg " +
          seg.base_offset.to_string() +
          " records=" +
          seg.records.to_string() +
          " bytes=" +
          seg.bytes.to_string() +
          " disk=" +
          actual_disk[i].to_string() +
          " compressed=" +
          (if seg.compressed { "true" } else { "false" }) +
          " tier=" +
          tiers[i],
        )
        i = i + 1
      }
    }
    close_log(log)
  })
}

///|
/// Print a VerifyReport in the shared fsck/maintain format.
fn print_verify(report : @log.VerifyReport) -> Unit {
  println("segments " + report.segments.to_string())
  println("records " + report.records.to_string())
  let mut ok = true
  match report.first_bad_offset {
    Some(off) => {
      ok = false
      println("corrupt: offset mismatch at " + off.to_string())
    }
    None => ()
  }
  match report.first_bad_checksum {
    Some(off) => {
      ok = false
      println("corrupt: checksum mismatch at " + off.to_string())
    }
    None => ()
  }
  if ok {
    println("ok")
  }
}

///|
/// Sweep the log and report whether offsets are contiguous throughout. With
/// `fast`, only segment metadata and stored whole-segment checksums are
/// checked (no record decoding) — much cheaper on large directories, but it
/// cannot detect corruption inside individual records. With `fix`, run a
/// repair pass first (quarantine segments failing their checksum, cut torn
/// tails, rebuild the manifest and sidecars) and then verify the result.
/// With `dry`, print only the repair plan (what would be truncated, isolated
/// or removed) and change nothing on disk.
fn cmd_fsck(
  dir : String,
  fast : Bool,
  fix : Bool,
  dry : Bool,
) -> Unit raise @io.IoError {
  if fix {
    run_locked(dir, true, () => {
      let rep = @backend_native.repair_log_dir(dir, ROLL_SIZE, dry_run=dry)
      if dry {
        println(
          "repair plan (dry-run): would truncate " +
          rep.truncated.to_string() +
          " isolate " +
          rep.isolated.to_string() +
          " remove-empty " +
          rep.removed_empty.to_string(),
        )
      } else {
        println(
          "repaired truncated " +
          rep.truncated.to_string() +
          " isolated " +
          rep.isolated.to_string() +
          " removed-empty " +
          rep.removed_empty.to_string(),
        )
        let log = open_log(dir)
        let report = if fast { log.verify_fast() } else { log.verify() }
        println("mode " + (if fast { "fast" } else { "full" }) + " (post-fix)")
        print_verify(report)
        close_log(log)
        // 6.2: repair isolates/truncates segments, shrinking tenant scopes.
        quota_recalc_storage_quiet(dir)
      }
    })
  } else {
    run_locked(dir, false, () => {
      let log = open_log(dir)
      let report = if fast { log.verify_fast() } else { log.verify() }
      println("mode " + (if fast { "fast" } else { "full" }))
      print_verify(report)
      close_log(log)
    })
  }
}

///|
fn cmd_prune(dir : String, keep : String) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let n = parse_count(keep)
    let dropped = log.retain_last(n, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    println("dropped " + dropped.to_string())
    @backend_native.flush_meta(dir, log)
    close_log(log)
    // 6.2: dropped segments shrink every tenant scope's payload measure —
    // refresh the ledgers so a stale (too-high) count cannot keep rejecting.
    quota_recalc_storage_quiet(dir)
  })
}

///|
fn cmd_prune_bytes(dir : String, max : String) -> Unit raise @io.IoError {
  let limit = @string.parse_int64(max) catch {
    _ => raise @io.IoError::Invalid("invalid bytes: " + max)
  }
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let dropped = log.retain_max_bytes(limit, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    println("dropped " + dropped.to_string())
    @backend_native.flush_meta(dir, log)
    close_log(log)
    quota_recalc_storage_quiet(dir)
  })
}

///|
/// Drop segments whose last record predates `cutoff` (timestamp-based retention).
fn cmd_prune_before(dir : String, ts : String) -> Unit raise @io.IoError {
  // Plain integers stay epoch milliseconds (the historical form); anything
  // else falls back to the 2.3 ISO-8601 parser — M216 granted ISO windows to
  // the scan family, but this retention sibling still rejected them
  // (`invalid timestamp: 2026-11-24T00:00:00Z`).
  let cutoff = @string.parse_int64(ts) catch {
    _ => {
      let ms = @core.parse_iso8601_ms(@utf8.encode(ts), -1L)
      if ms < 0 {
        raise @io.IoError::Invalid("invalid timestamp: " + ts)
      }
      ms
    }
  }
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let dropped = log.retain_before(cutoff, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    println("dropped " + dropped.to_string())
    @backend_native.flush_meta(dir, log)
    close_log(log)
    quota_recalc_storage_quiet(dir)
  })
}

///|
/// Drop segments whose last record is older than `ttl` ms relative to now.

///|
/// Append a TTL expiry event to `<dir>/TTL_AUDIT` (JSONL), so retention
/// actions stay auditable beyond the one-line command output. Atomic append
/// (O_APPEND), so concurrent maintain passes never overwrite each other.
/// When the live trail has outgrown the shared audit auto-rotate threshold
/// it rotates first (3.4 fourth round): maintain appends on every pass and
/// an unbounded TTL_AUDIT eventually outgrows the disk — the exact failure
/// M210 fixed for the operation audit. The callers hold the directory
/// exclusive lock, so the rotation cannot race a concurrent append.
fn append_ttl_audit(
  dir : String,
  policy_text : String,
  dropped : Int32,
  expired : Int32,
  rewritten : Int32,
  renumbered : Bool,
  cursors_cleared : Int32,
  trigger : String,
) -> Unit {
  let path = ttl_audit_path(dir)
  maybe_rotate_ttl_audit(dir, path)
  let prev = audit_prev_hash(path)
  let line = "{\"ts\":" +
    now_ms().to_string() +
    ",\"event\":\"ttl_expire\"" +
    ",\"trigger\":\"" +
    json_escape_str(trigger) +
    "\"" +
    ",\"segments_dropped\":" +
    dropped.to_string() +
    ",\"segments_rewritten\":" +
    rewritten.to_string() +
    ",\"offsets_renumbered\":" +
    (if renumbered { "true" } else { "false" }) +
    ",\"cursors_cleared\":" +
    cursors_cleared.to_string() +
    ",\"records_expired\":" +
    expired.to_string() +
    ",\"policy\":\"" +
    json_escape_str(policy_text) +
    "\",\"prev\":\"" +
    prev +
    "\"}\n"
  let body = @utf8.encode(line)
  let ok : Bool = match
    (Some(@backend_native.append_file(path, body)) catch { _ => None }) {
    Some(_) => true
    None => false
  }
  // Roll the in-process chain tail only when the bytes actually landed:
  // rolling after a failed append would make the next event link to a tail
  // that does not exist, i.e. guarantee a broken chain. The size mirrors the
  // cache-freshness contract of audit_prev_hash (append_file creates the
  // file, so a successful append means the file now ends at body.length()).
  if ok {
    set_audit_chain_tail(
      path,
      @backend_native.file_size(path),
      @core.crc32(@core.slice(body, 0, body.length() - 1)),
    )
  }
}

///|
/// The TTL audit path (6.3): `<dir>/TTL_AUDIT` — renamed from the legacy
/// `TTL_AUDIT.log` (whose `.log` suffix made recovery treat it as a
/// segment) on first use, keeping prior history.
fn ttl_audit_path(dir : String) -> String {
  let legacy = dir + "/TTL_AUDIT.log"
  if @backend_native.file_exists(legacy) {
    ignore(@backend_native.rename_file(legacy, dir + "/TTL_AUDIT"))
  }
  dir + "/TTL_AUDIT"
}

///|
/// Rotate the TTL audit trail into `TTL_AUDIT.N` (3.4 fourth round): the
/// same shift-and-prune scheme as the operation audit (`AUDIT.N`), with one
/// difference — no rotate-complete event is written anywhere (the TTL trail
/// has no actor dimension and a rotation is not a retention decision). The
/// fresh live file starts with a reset chain head, so every rotation is an
/// independently verifiable chain. The callers hold the directory exclusive
/// lock.
fn ttl_audit_rotate(dir : String, keep_n : Int32) -> Unit {
  let base = ttl_audit_path(dir)
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  for n in names {
    if n.has_prefix("TTL_AUDIT.") {
      let s = @string.parse_int(n[10:n.length()].to_owned()) catch { _ => -1 }
      if s >= keep_n {
        ignore(@backend_native.remove_file(dir + "/" + n))
      }
    }
  }
  let mut i = keep_n - 1
  while i >= 1 {
    let from = base + "." + i.to_string()
    let to = base + "." + (i + 1).to_string()
    if @backend_native.file_exists(from) {
      ignore(@backend_native.rename_file(from, to))
    }
    i = i - 1
  }
  if @backend_native.file_exists(base) {
    ignore(@backend_native.rename_file(base, base + ".1"))
  }
  ignore(@backend_native.write_file(base, b"") catch { _ => () })
  // The TTL trail has no tail anchor (the anchor guards the operation-audit
  // trail, whose verify reports it); its chain walk stays row-relative.
  set_audit_chain_tail(base, (0 : Int64), (0 : UInt32))
}

///|
/// Rotate the TTL audit trail before appending when the live file has
/// outgrown the shared audit auto-rotate threshold (`MOONLOG_AUDIT_ROTATE_BYTES`,
/// 64 MiB default, 0 disables — one env governs both trails so neither can
/// be quietly unbounded). Best effort: a failed stat or rotation never
/// blocks the audit write itself; the next event retries.
fn maybe_rotate_ttl_audit(dir : String, path : String) -> Unit {
  let cap = audit_auto_rotate_bytes()
  if cap <= 0 {
    return
  }
  let size = @backend_native.file_size(path)
  if size >= cap {
    ttl_audit_rotate(dir, 5)
  }
}

///|
/// Read-only query over `<dir>/TTL_AUDIT` (3.4 "cleanup stays auditable" —
/// the trail used to be write-only, inspectable only by raw `cat`). Events
/// are the JSONL lines `append_ttl_audit` writes; `--since/--until` filter on
/// the event `ts` (ms), `--limit` caps the output (0 = unlimited, default
/// 20), `--json` emits a JSON array, and `--verify` reports line integrity
/// (every line must parse as JSON carrying `ts`/`event`/`trigger`).
fn cmd_ttl_audit(
  dir : String,
  since : String?,
  until : String?,
  limit : String?,
  json : Bool,
  verify : Bool,
) -> Unit raise @io.IoError {
  let since_ms : Int64? = match since {
    Some(s) => Some(parse_ts_arg("since", s))
    None => None
  }
  let until_ms : Int64? = match until {
    Some(s) => Some(parse_ts_arg("until", s))
    None => None
  }
  let limit_n : Int32 = match limit {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid limit: " + s)
      }
    None => 20
  }
  if limit_n < 1 {
    raise @io.IoError::Invalid("limit must be >= 1")
  }
  let path = ttl_audit_path(dir)
  // Rotated siblings (`TTL_AUDIT.N`) read oldest-first, then the live file —
  // the order `audit_read_lines` uses, so events stay in causal order across
  // rotations and verify walks every chain (3.4 fourth round: before this,
  // rotation hid the history from the query and --verify alike).
  let lines : Array[Bytes] = []
  let chain_files : Array[String] = []
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let rotated : Array[(Int32, String)] = []
  for n in names {
    if n.has_prefix("TTL_AUDIT.") {
      let s = @string.parse_int(n[10:n.length()].to_owned()) catch { _ => -1 }
      if s > 0 {
        rotated.push((s, n))
      }
    }
  }
  rotated.sort_by(fn(a, b) { b.0.compare(a.0) })
  for item in rotated {
    let data = @backend_native.read_file(dir + "/" + item.1)
    let (rows, _) = split_complete_lines(data, true)
    for r in rows {
      lines.push(r)
    }
    chain_files.push(dir + "/" + item.1)
  }
  if @backend_native.file_exists(path) {
    let data = @backend_native.read_file(path)
    let (rows, _) = split_complete_lines(data, true)
    for r in rows {
      lines.push(r)
    }
    chain_files.push(path)
  }
  let total = lines.length()
  let mut valid = 0
  let mut invalid = 0
  let mut shown = 0
  let out = StringBuilder()
  for line in lines {
    let fields : Array[(Bytes, Bytes)]? = Some(@core.json_object_fields(line)) catch {
      _ => None
    }
    match fields {
      Some(pairs) => {
        let mut ts : Int64? = None
        let mut event = ""
        let mut trigger = ""
        let mut dropped = ""
        let mut rewritten = ""
        let mut renumbered = ""
        let mut cursors = ""
        let mut expired = ""
        let mut policy = ""
        let mut ok = false
        for pair in pairs {
          let k = @utf8.decode_lossy(pair.0)
          let v = @utf8.decode_lossy(pair.1)
          if k == "ts" {
            let n = @string.parse_int64(v) catch { _ => (0 : Int64) }
            if n > 0 {
              ts = Some(n)
              ok = true
            }
          } else if k == "event" {
            event = v
          } else if k == "trigger" {
            trigger = v
          } else if k == "segments_dropped" {
            dropped = v
          } else if k == "segments_rewritten" {
            rewritten = v
          } else if k == "offsets_renumbered" {
            renumbered = v
          } else if k == "cursors_cleared" {
            cursors = v
          } else if k == "records_expired" {
            expired = v
          } else if k == "policy" {
            policy = v
          }
        }
        if ok {
          valid = valid + 1
        } else {
          invalid = invalid + 1
        }
        if ok {
          match (since_ms, until_ms) {
            (Some(s), _) =>
              match ts {
                Some(t) => if t < s { continue }
                None => ()
              }
            (_, Some(u)) =>
              match ts {
                Some(t) => if t > u { continue }
                None => ()
              }
            _ => ()
          }
          if shown >= limit_n {
            continue
          }
          shown = shown + 1
          if verify {
            // Verify-only mode: count integrity, print nothing per event.
            continue
          }
          if json {
            out.write_string(
              line_text_of_event(
                ts, event, trigger, dropped, rewritten, renumbered, cursors, expired,
                policy,
              ),
            )
            out.write_string(",")
          } else {
            let t_s = match ts {
              Some(t) => t.to_string()
              None => "-"
            }
            println(
              t_s +
              "  " +
              trigger +
              "  dropped=" +
              dropped +
              "  rewritten=" +
              rewritten +
              "  renumbered=" +
              (if renumbered.length() == 0 { "false" } else { renumbered }) +
              "  cursors=" +
              (if cursors.length() == 0 { "0" } else { cursors }) +
              "  expired=" +
              expired +
              "  policy=" +
              policy,
            )
          }
        }
      }
      None => invalid = invalid + 1
    }
  }
  if json && verify {
    // 6.3 third pass: chain integrity for the TTL trail too — a middle row
    // removed or rewritten stays valid JSON but breaks its `prev` link.
    let broken = ttl_audit_chain_check(chain_files)
    println(
      "{\"lines\":" +
      total.to_string() +
      ",\"valid\":" +
      valid.to_string() +
      ",\"invalid\":" +
      invalid.to_string() +
      ",\"status\":\"" +
      (if invalid == 0 { "ok" } else { "corrupt" }) +
      "\",\"chain_ok\":" +
      (if broken < 0 { "true" } else { "false" }) +
      "}",
    )
  } else if json {
    let body = out.to_string()
    let trimmed = if body.length() > 0 && body.has_suffix(",") {
      body.substring(start=0, end=body.length() - 1)
    } else {
      body
    }
    println("[" + trimmed + "]")
  } else if verify {
    let broken = ttl_audit_chain_check(chain_files)
    println(
      "lines " +
      total.to_string() +
      ", valid " +
      valid.to_string() +
      ", invalid " +
      invalid.to_string() +
      (if invalid == 0 { " — ok" } else { " — corrupt" }) +
      (if broken < 0 {
        ", chain ok"
      } else {
        ", chain broken at row " + broken.to_string()
      }),
    )
  } else {
    println(
      "(" + shown.to_string() + " events, " + total.to_string() + " lines)",
    )
  }
}

///|
/// Chain integrity across every file of the TTL audit trail (3.4 fourth
/// round): each rotation is an independently verifiable chain (the fresh
/// live file starts with a reset chain head), so `--verify` walks all of
/// them oldest-first and reports the first broken row; -1 when every chain
/// holds.
fn ttl_audit_chain_check(files : Array[String]) -> Int32 {
  for f in files {
    let broken = audit_chain_check_file(f)
    if broken >= 0 {
      return broken
    }
  }
  -1
}

///|
/// One event serialized as a compact JSON object for `ttl-audit --json`.
fn line_text_of_event(
  ts : Int64?,
  event : String,
  trigger : String,
  dropped : String,
  rewritten : String,
  renumbered : String,
  cursors : String,
  expired : String,
  policy : String,
) -> String {
  let t_s = match ts {
    Some(t) => t.to_string()
    None => "null"
  }
  "{\"ts\":" +
  t_s +
  ",\"event\":\"" +
  json_escape_str(event) +
  "\",\"trigger\":\"" +
  json_escape_str(trigger) +
  "\",\"segments_dropped\":" +
  (if dropped.length() == 0 { "0" } else { dropped }) +
  ",\"segments_rewritten\":" +
  (if rewritten.length() == 0 { "0" } else { rewritten }) +
  ",\"offsets_renumbered\":" +
  (if renumbered.length() == 0 { "false" } else { renumbered }) +
  ",\"cursors_cleared\":" +
  (if cursors.length() == 0 { "0" } else { cursors }) +
  ",\"records_expired\":" +
  (if expired.length() == 0 { "0" } else { expired }) +
  ",\"policy\":\"" +
  json_escape_str(policy) +
  "\"}"
}

///|
/// Policy-driven TTL expiry (3.4): read `<dir>/TTL` — `default <days>`,
/// `service <name> <days>` and `level <level> <days>` lines ('#' comments
/// allowed) — evaluate every record (service matches the key, level the
/// parsed level field; the stricter one wins, default otherwise) and drop
/// segments whose records have all expired. `--dry-run` prints the plan
/// without touching data; every applied run appends a JSONL event to
/// `<dir>/TTL_AUDIT` so cleanup stays auditable.
fn cmd_ttl_expire(
  dir : String,
  dry_run : Bool,
  json : Bool,
) -> Unit raise @io.IoError {
  let ppath = dir + "/TTL"
  let raw = if @backend_native.file_exists(ppath) {
    @backend_native.read_file(ppath)
  } else {
    b""
  }
  let base : @core.TtlPolicy = if raw.length() == 0 {
    { default_days: -1, rules: [], }
  } else {
    match @core.parse_ttl_policy(raw) {
      Some(p) => p
      None => raise @io.IoError::Invalid("invalid TTL policy file: " + ppath)
    }
  }
  // 6.2: per-tenant retain-days overrides join as prefix rules (strictest
  // matching rule wins, so quotas only tighten file-based retention). Apply
  // them even when the TTL file is absent: a QUOTA-only retention policy must
  // not silently no-op.
  let policy = effective_ttl_policy(dir, base)
  if policy.default_days < 0 && policy.rules.length() == 0 {
    if json {
      println(
        "{\"policy\":false,\"dry_run\":" +
        (if dry_run { "true" } else { "false" }) +
        ",\"segments_dropped\":0,\"segments_rewritten\":0,\"offsets_renumbered\":false,\"cursors_cleared\":0,\"records_expired\":0}",
      )
    } else {
      println(
        "no retention policy (TTL absent and no QUOTA retain-days) — nothing to do",
      )
    }
    return
  }
  let audit_policy = if raw.length() > 0 {
    @utf8.decode_lossy(raw)
  } else {
    "from QUOTA retain-days"
  }
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let (dropped, expired, rewritten, renumbered) = log.expire_by_policy(
      now_ms(),
      policy,
      apply=!dry_run,
      on_drop=seg => {
        @backend_native.remove_segment_files(dir, seg.base_offset)
        seg.writer.close()
      },
    )
    @backend_native.flush_meta(dir, log)
    close_log(log)
    let mut cursors_cleared = 0
    let mut dedup_cleared = false
    if !dry_run {
      if renumbered {
        cursors_cleared = @backend_native.clear_consumer_cursor_files(dir)
        dedup_cleared = @backend_native.remove_file(dir + "/" + DEDUP_FILE)
      }
      quota_recalc_storage_quiet(dir)
      append_ttl_audit(
        dir, audit_policy, dropped, expired, rewritten, renumbered, cursors_cleared,
        "cli",
      )
    }
    if json {
      println(
        "{\"policy\":true,\"dry_run\":" +
        (if dry_run { "true" } else { "false" }) +
        ",\"segments_dropped\":" +
        dropped.to_string() +
        ",\"segments_rewritten\":" +
        rewritten.to_string() +
        ",\"offsets_renumbered\":" +
        (if renumbered { "true" } else { "false" }) +
        ",\"cursors_cleared\":" +
        cursors_cleared.to_string() +
        ",\"records_expired\":" +
        expired.to_string() +
        ",\"audited\":" +
        (if dry_run { "false" } else { "true" }) +
        "}",
      )
    } else if dry_run {
      println(
        "dry-run: would drop " +
        dropped.to_string() +
        " segment(s), " +
        rewritten.to_string() +
        " rewritten, " +
        expired.to_string() +
        " record(s) expired",
      )
    } else {
      println(
        "dropped " +
        dropped.to_string() +
        " segment(s), " +
        rewritten.to_string() +
        " rewritten, " +
        expired.to_string() +
        " record(s) expired (audited)" +
        (if renumbered {
          " [offsets renumbered; " +
          cursors_cleared.to_string() +
          " consumer cursor(s) cleared]"
        } else {
          ""
        }),
      )
      if dedup_cleared {
        println(
          "dedup index cleared: renumbered offsets no longer match its rows (rebuilt from the log on the next dedup run)",
        )
      }
    }
  })
}

///|
/// Drop segments whose last record is older than now-ttl.
fn cmd_prune_expired(dir : String, ttl : String) -> Unit raise @io.IoError {
  let ttl_ms = @string.parse_int64(ttl) catch {
    _ => raise @io.IoError::Invalid("invalid ttl: " + ttl)
  }
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let dropped = log.retain_before(now_ms() - ttl_ms, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    println("dropped " + dropped.to_string())
    @backend_native.flush_meta(dir, log)
    close_log(log)
    quota_recalc_storage_quiet(dir)
  })
}

///|
/// Drop rolled-over segments whose records have all been superseded by later
/// records for the same key (no live data is lost).
fn cmd_prune_superseded(dir : String, dry_run : Bool) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let index = log.build_key_index()
    if dry_run {
      let would = log.count_superseded(index)
      println("would drop " + would.to_string() + " segments")
    } else {
      let dropped = log.prune_superseded(index, seg => {
        @backend_native.remove_segment_files(dir, seg.base_offset)
        seg.writer.close()
      })
      println("dropped " + dropped.to_string())
      @backend_native.flush_meta(dir, log)
      quota_recalc_storage_quiet(dir)
    }
    close_log(log)
  })
}

///|
/// Merge contiguous rolled-over segments until at most `max_segments` remain.
fn cmd_merge(dir : String, max_str : String) -> Unit raise @io.IoError {
  let max = @string.parse_int(max_str) catch {
    _ => raise @io.IoError::Invalid("invalid segment count: " + max_str)
  }
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let merged = log.merge_segments(max, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    println("merged " + merged.to_string())
    @backend_native.flush_meta(dir, log)
    close_log(log)
  })
}

///|
/// One maintenance pass inside the exclusive lock: merge contiguous
/// rolled-over segments down to `max_segments`, drop fully-superseded
/// segments, fold away expired records when `ttl_ms` is given, then flush the
/// manifest and sidecars. Returns `(merged, dropped, folded)`; `folded` is -1
/// when no TTL was given.
fn run_maintenance(
  dir : String,
  max_segments : Int32,
  ttl_ms : Int64?,
) -> (Int32, Int32, Int32, Int32) raise @io.IoError {
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let merged = log.merge_segments(max_segments, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    let index = log.build_key_index()
    let dropped = log.prune_superseded(index, seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    let folded : Int32 = match ttl_ms {
      Some(t) =>
        log.compact_expired(now_ms(), t, on_drop=seg => {
          @backend_native.remove_segment_files(dir, seg.base_offset)
          seg.writer.close()
        })
      None => -1
    }
    let packed = @backend_native.compress_rolled_segments(dir, log)
    // Automatic differentiated-TTL expiry when a policy file exists (3.4):
    // every serve/maintain pass re-evaluates retention and audits the run.
    let ttl_path = dir + "/TTL"
    let raw_policy = if @backend_native.file_exists(ttl_path) {
      @backend_native.read_file(ttl_path)
    } else {
      b""
    }
    let base_policy : @core.TtlPolicy = if raw_policy.length() == 0 {
      { default_days: -1, rules: [], }
    } else {
      match @core.parse_ttl_policy(raw_policy) {
        Some(p) => p
        None => { default_days: -1, rules: [], }
      }
    }
    let policy = effective_ttl_policy(dir, base_policy)
    if policy.default_days >= 0 || policy.rules.length() > 0 {
      let (td, te, tr, tre) = log.expire_by_policy(now_ms(), policy, on_drop=seg => {
        @backend_native.remove_segment_files(dir, seg.base_offset)
        seg.writer.close()
      })
      let mut cursors_cleared = 0
      if tre {
        cursors_cleared = @backend_native.clear_consumer_cursor_files(dir)
        ignore(@backend_native.remove_file(dir + "/" + DEDUP_FILE))
      }
      let audit_policy = if raw_policy.length() > 0 {
        @utf8.decode_lossy(raw_policy)
      } else {
        "from QUOTA retain-days"
      }
      append_ttl_audit(
        dir, audit_policy, td, te, tr, tre, cursors_cleared, "maintain",
      )
    }
    // Build missing inverted/field-column sidecars so indexed queries load
    // them instead of rebuilding from data (3.2). The active segment is
    // excluded: it can grow after this pass, and a persisted index would make
    // the next indexed search miss the appended records. Remove any stale
    // active sidecar left by an older version.
    let n_segs = log.segment_count()
    let mut si = 0
    for seg in log.segments {
      if si == n_segs - 1 {
        @backend_native.remove_segment_inv(dir, seg.base_offset)
      } else if !@backend_native.has_segment_inv(dir, seg.base_offset) {
        seg.ensure_inv_index()
        match seg.inv_index {
          Some(ix) =>
            @backend_native.save_segment_inv(dir, seg.base_offset, ix.encode())
          None => ()
        }
      }
      si = si + 1
    }
    @backend_native.flush_meta(dir, log)
    close_log(log)
    quota_recalc_storage_quiet(dir)
    (merged, dropped, folded, packed)
  })
}

///|
/// Parse a `maintain`/`serve` TTL argument (milliseconds).
fn parse_ttl(ttl : String?) -> Int64? raise @io.IoError {
  match ttl {
    Some(s) =>
      Some(
        @string.parse_int64(s) catch {
          _ => raise @io.IoError::Invalid("invalid ttl: " + s)
        },
      )
    None => (None : Int64?)
  }
}

///|
/// One-shot maintenance: merge contiguous rolled-over segments down to
/// `max_segments`, drop fully-superseded segments, fold away expired records
/// when `ttl` is given, then finish with an fsck report.
fn cmd_maintain(
  dir : String,
  max_str : String,
  ttl : String?,
) -> Unit raise @io.IoError {
  let max = @string.parse_int(max_str) catch {
    _ => raise @io.IoError::Invalid("invalid segment count: " + max_str)
  }
  let ttl_ms = parse_ttl(ttl)
  let (merged, dropped, folded, packed) = run_maintenance(dir, max, ttl_ms)
  println("merged " + merged.to_string())
  println("superseded dropped " + dropped.to_string())
  println("compressed " + packed.to_string())
  // Automatic cold tiering when a TIER policy exists (3.6 third round):
  // after the pass, rolled segments beyond the warm count move to the
  // persisted cold-dir — tiering no longer depends on an operator running
  // `tier` by hand. tier_log_dir runs its own open/compress/close lifecycle
  // and must come after run_maintenance released the log.
  let (tier_cold, tier_warm) = load_tier_policy(dir)
  let tiered : Int32 = if tier_cold.length() > 0 {
    @backend_native.tier_log_dir(dir, tier_cold, ROLL_SIZE, tier_warm.to_int())
  } else {
    0
  }
  println("tiered " + tiered.to_string())
  match ttl_ms {
    Some(_) => println("expired folded " + folded.to_string())
    None => ()
  }
  run_locked(dir, false, () => {
    let reopened = open_log(dir)
    let report = reopened.verify()
    print_verify(report)
    close_log(reopened)
  })
}

///|
/// Periodic maintenance loop: run the one-shot `maintain` pipeline (merge
/// contiguous rolled segments down to `max_segments`, prune superseded
/// segments, fold expired records when a TTL is given, compress rolled-over
/// segments) and flush metadata, then sleep and repeat. `--every ms` (or
/// `MOONLOG_SERVE_INTERVAL`, default 60000) selects the pause between passes;
/// `--fsck-every N` runs a fast fsck every N cycles and prints its report;
/// `--once` runs a single pass and returns, which keeps the command
/// scriptable and testable.
fn cmd_serve(
  dir : String,
  max_str : String,
  ttl : String?,
  every : String?,
  fsck_every : String?,
  once : Bool,
) -> Unit raise @io.IoError {
  let max = @string.parse_int(max_str) catch {
    _ => raise @io.IoError::Invalid("invalid segment count: " + max_str)
  }
  let ttl_ms = parse_ttl(ttl)
  let every_ms = match every {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid interval: " + s)
      }
    None =>
      match @env.get_env_var("MOONLOG_SERVE_INTERVAL") {
        Some(v) => @string.parse_int(v) catch { _ => 60000 }
        None => 60000
      }
  }
  let fsck_n = match fsck_every {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid fsck interval: " + s)
      }
    None => 0
  }
  let mut cycle = 0
  let mut go = true
  while go {
    let (merged, dropped, folded, packed) = run_maintenance(dir, max, ttl_ms)
    let (tier_cold, tier_warm) = load_tier_policy(dir)
    if tier_cold.length() > 0 {
      ignore(
        @backend_native.tier_log_dir(
          dir,
          tier_cold,
          ROLL_SIZE,
          tier_warm.to_int(),
        ),
      )
    }
    cycle = cycle + 1
    let mut line = "cycle " +
      cycle.to_string() +
      ": merged " +
      merged.to_string() +
      " superseded dropped " +
      dropped.to_string() +
      " compressed " +
      packed.to_string()
    match ttl_ms {
      Some(_) => line = line + " expired folded " + folded.to_string()
      None => ()
    }
    println(line)
    if fsck_n > 0 && cycle % fsck_n == 0 {
      let lock = @backend_native.DirLock::acquire_timeout(
        dir,
        false,
        lock_timeout_ms(),
      )
      let log = open_log(dir)
      let report = log.verify_fast()
      println("fsck cycle " + cycle.to_string() + ":")
      print_verify(report)
      close_log(log)
      lock.release()
    }
    if once {
      go = false
    } else {
      @backend_native.sleep_ms(every_ms)
    }
  }
}

///|
/// Poll a consumer cursor batch. `start` may be `-` to resume from the
/// persisted position written by `cursor-commit`.
fn cmd_cursor(
  dir : String,
  start : String,
  limit : String,
) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let from = if start == "-" || start == "auto" {
      @backend_native.load_cursor(dir)
    } else {
      parse_offset(start)
    }
    let log = open_log(dir)
    let cur = @log.ConsumerCursor::new(from)
    let recs = cur.poll(log, parse_count(limit))
    for rec in recs {
      print_record(rec)
    }
    println("cursor " + cur.position().to_string())
    close_log(log)
  })
}

///|
/// Report how far every persisted consumer cursor (default and named) trails
/// the log's end, so stalled consumers are visible at a glance.
fn cmd_cursor_lag(dir : String) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let next = log.next_offset()
    let positions = @backend_native.list_cursor_positions(dir)
    if positions.length() == 0 {
      println("(no cursors)")
    }
    for pair in positions {
      let (name, pos) = pair
      let label = if name.length() == 0 { "-" } else { name }
      let lag = if next > pos { next - pos } else { (0 : UInt64) }
      println(
        "cursor " +
        label +
        " position " +
        pos.to_string() +
        " lag " +
        lag.to_string(),
      )
    }
    println("next_offset " + next.to_string())
    close_log(log)
  })
}

///|
/// Persist a consumer cursor position so a later `cursor -` resumes there.
fn cmd_cursor_commit(dir : String, position : String) -> Unit raise @io.IoError {
  let pos = parse_offset(position)
  run_locked(dir, true, () => @backend_native.save_cursor(dir, pos))
  println("cursor " + pos.to_string())
}

///|
/// Persist a named consumer cursor position (`CURSOR.<name>`).
fn cmd_cursor_save(
  dir : String,
  name : String,
  position : String,
) -> Unit raise @io.IoError {
  if name.length() == 0 {
    raise @io.IoError::Invalid("cursor name must not be empty")
  }
  let pos = parse_offset(position)
  run_locked(dir, true, () => @backend_native.save_named_cursor(dir, name, pos))
  println("cursor " + name + " " + pos.to_string())
}

///|
/// Read a named consumer cursor position (`CURSOR.<name>`).
fn cmd_cursor_load(dir : String, name : String) -> Unit raise @io.IoError {
  if name.length() == 0 {
    raise @io.IoError::Invalid("cursor name must not be empty")
  }
  let pos = @backend_native.load_named_cursor(dir, name)
  println("cursor " + name + " " + pos.to_string())
}

///|
/// List every persisted named consumer cursor and its position.
fn cmd_cursor_list(dir : String) -> Unit raise @io.IoError {
  let names = @backend_native.list_named_cursors(dir)
  if names.length() == 0 {
    println("(no named cursors)")
  } else {
    for name in names {
      let pos = @backend_native.load_named_cursor(dir, name)
      println(name + " " + pos.to_string())
    }
  }
}

///|
/// Delete a named consumer cursor position file.
fn cmd_cursor_drop(dir : String, name : String) -> Unit raise @io.IoError {
  if name.length() == 0 {
    raise @io.IoError::Invalid("cursor name must not be empty")
  }
  @backend_native.remove_named_cursor(dir, name)
  println("dropped cursor " + name)
}

///|
/// Report whether a key is currently live, using segment Bloom filters to skip
/// segments that cannot contain it.
fn cmd_has_key(dir : String, key : String) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let kb = @utf8.encode(key)
    require_scope(dir, "has-key", kb)
    let log = open_log(dir)
    match log.get_latest_bloom(kb) {
      Some(_) => println("present")
      None => println("absent")
    }
    close_log(log)
  })
}

///|
fn cmd_getkey(dir : String, key : String) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    let kb = @utf8.encode(key)
    require_scope(dir, "getkey", kb)
    let log = open_log(dir)
    let index = log.build_key_index()
    match log.get_latest(index, kb) {
      Some(rec) => print_record(rec)
      None => println("not found")
    }
    close_log(log)
  })
}

///|
/// Read keys from a file, one per line (blank lines skipped).
fn keys_from_file(file : String) -> Array[Bytes] {
  let data = @backend_native.read_file(file)
  let out : Array[Bytes] = []
  let n = data.length()
  let mut start = 0
  let mut i = 0
  while i <= n {
    if i == n || data.at(i) == (10 : Byte) {
      if i > start {
        out.push(@core.slice(data, start, i))
      }
      start = i + 1
    }
    i = i + 1
  }
  out
}

///|
/// Latest live value for each of several keys, in the given order.
fn cmd_get_many(dir : String, keys : Array[Bytes]) -> Unit raise @io.IoError {
  run_locked(dir, false, () => {
    for k in keys {
      require_scope(dir, "get-many", k)
    }
    let log = open_log(dir)
    let recs = log.get_many(keys)
    let mut i = 0
    for rec in recs {
      match rec {
        Some(r) => print_record(r)
        None => println(bytes_to_string(keys[i]) + ": not found")
      }
      i = i + 1
    }
    close_log(log)
  })
}

///|
/// Latest live value for `key`, treating records older than `ttl` ms as gone.
fn cmd_getkey_live(
  dir : String,
  key : String,
  ttl : String,
) -> Unit raise @io.IoError {
  let ttl_ms = @string.parse_int64(ttl) catch {
    _ => raise @io.IoError::Invalid("invalid ttl: " + ttl)
  }
  run_locked(dir, false, () => {
    let kb = @utf8.encode(key)
    require_scope(dir, "getkey-live", kb)
    let log = open_log(dir)
    let index = log.build_key_index()
    match log.get_latest_at(index, kb, now_ms(), ttl_ms) {
      Some(rec) => print_record(rec)
      None => println("not found")
    }
    close_log(log)
  })
}

///|
/// Rewrite the directory with only the live keys (latest puts), dropping
/// tombstones and superseded history, then refresh the manifest.
fn cmd_compact(dir : String) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let n = log.compact(on_drop=seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    @backend_native.flush_meta(dir, log)
    // Compaction replays the live snapshot into a renumbered offset space,
    // so committed cursor positions point past the new end (6.6): clearing
    // the files makes consumers restart from 0 instead of silently skipping.
    let cleared = @backend_native.clear_cursor_files(dir)
    // The DEDUP sidecar stores per-record offsets. Compaction renumbers the
    // offset space, so those rows no longer identify the records they were
    // appended for: a later crash-recovery scan would trust a stale maximum
    // offset and skip the new tail (a replayed ID then duplicates). Drop the
    // sidecar; the embedded __uid= markers rebuild it on the next dedup run.
    let dedup_cleared = @backend_native.remove_file(dir + "/" + DEDUP_FILE)
    println("compacted " + n.to_string() + " records")
    println(
      "cursors cleared: " +
      cleared.to_string() +
      " file(s) (offsets renumbered; consumers restart from 0)",
    )
    if dedup_cleared {
      println(
        "dedup index cleared: renumbered offsets no longer match its rows (rebuilt from the log on the next dedup run)",
      )
    }
    close_log(log)
    quota_recalc_storage_quiet(dir)
  })
}

///|
/// Rewrite the directory with unexpired live keys: like `compact`, but keys
/// whose latest record has expired (`now - ts > ttl`) are dropped too.
/// Offsets are renumbered from 0.
fn cmd_compact_expired(dir : String, ttl : String) -> Unit raise @io.IoError {
  let ttl_ms = @string.parse_int64(ttl) catch {
    _ => raise @io.IoError::Invalid("invalid ttl: " + ttl)
  }
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let n = log.compact_expired(now_ms(), ttl_ms, on_drop=seg => {
      @backend_native.remove_segment_files(dir, seg.base_offset)
      seg.writer.close()
    })
    @backend_native.flush_meta(dir, log)
    // Same cursor rule as compact: the rewrite renumbers the offset space,
    // so committed positions would silently skip the renumbered records.
    let cleared = @backend_native.clear_cursor_files(dir)
    // The DEDUP sidecar stores per-record offsets. Compaction renumbers the
    // offset space, so those rows no longer identify the records they were
    // appended for: a later crash-recovery scan would trust a stale maximum
    // offset and skip the new tail (a replayed ID then duplicates). Drop the
    // sidecar; the embedded __uid= markers rebuild it on the next dedup run.
    let dedup_cleared = @backend_native.remove_file(dir + "/" + DEDUP_FILE)
    println("compacted " + n.to_string() + " records")
    println(
      "cursors cleared: " +
      cleared.to_string() +
      " file(s) (offsets renumbered; consumers restart from 0)",
    )
    if dedup_cleared {
      println(
        "dedup index cleared: renumbered offsets no longer match its rows (rebuilt from the log on the next dedup run)",
      )
    }
    close_log(log)
    quota_recalc_storage_quiet(dir)
  })
}

///|
/// Compress every rolled-over (non-active) segment in place. The active segment
/// keeps growing, so it is left uncompressed. `algo` is `columnar` (default),
/// `rle` or `lzss`. `columnar` falls back to LZSS when the row stream does not
/// parse or the column frame would not be smaller.
fn cmd_compress(
  dir : String,
  algo : String,
  dry_run : Bool,
) -> Unit raise @io.IoError {
  let a = if algo == "rle" {
    1
  } else if algo == "lzss" || algo == "lz" {
    2
  } else if algo == "columnar" || algo == "col" {
    3
  } else {
    raise @io.IoError::Invalid("unknown compression algorithm: " + algo)
  }
  run_locked(dir, true, () => {
    if dry_run {
      let would = @backend_native.count_compressible_segments(
        dir,
        ROLL_SIZE,
        algo=a,
      )
      println("would compress " + would.to_string() + " segments")
    } else {
      let n = @backend_native.compress_log_dir(dir, ROLL_SIZE, algo=a)
      println("compressed " + n.to_string() + " segments")
    }
  })
}

///|
/// Tier a directory into hot/warm/cold storage: rolled segments are
/// compressed in place (warm), and segments older than the newest `--warm N`
/// rolled ones are moved into `cold-dir` with symlinks left behind (cold), so
/// readers, verification and backups keep working unchanged. `--dry-run`
/// prints the plan without touching anything.
fn cmd_tier(
  dir : String,
  cold_dir : String,
  warm : String?,
  dry : Bool,
  json : Bool,
) -> Unit raise @io.IoError {
  // A relative cold path would make the per-segment symlink resolve relative
  // to the main directory and silently point at nothing (segments become
  // unreadable). Demand an absolute path so tiering cannot break reads.
  if cold_dir.length() == 0 || cold_dir.at(0).to_int() != 47 {
    raise @io.IoError::Invalid("cold-dir must be an absolute path: " + cold_dir)
  }
  let warm_n = match warm {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid warm count: " + s)
      }
    None => 1
  }
  // A negative count sweeps the cut past the active segment: the engine
  // rejects it too, but refusing here keeps --dry-run honest and fails
  // before any lock or copy work happens.
  if warm_n < 0 {
    raise @io.IoError::Invalid("warm count must be >= 0: " + warm_n.to_string())
  }
  if dry {
    run_locked(dir, false, () => {
      let log = open_log(dir)
      let n = log.segment_count()
      let cut = n - 1 - warm_n
      // Count only segments still on the hot path: a repeated `tier` passes
      // the same cut but the engine skips existing cold symlinks, so the old
      // dry-run over-reported work that would not happen.
      let mut to_move = 0
      let mut i = 0
      while i < n && i < cut {
        let name = @segment.segment_file_name(log.segments[i].base_offset)
        if !@backend_native.is_symlink(dir + "/" + name) {
          to_move = to_move + 1
        }
        i = i + 1
      }
      close_log(log)
      if json {
        println(
          "{\"dry_run\":true,\"segments\":" +
          n.to_string() +
          ",\"cold\":" +
          to_move.to_string() +
          ",\"warm\":" +
          warm_n.to_string() +
          ",\"cold_dir\":\"" +
          json_escape_str(cold_dir) +
          "\"}",
        )
      } else {
        println(
          "tier plan: " +
          to_move.to_string() +
          " cold of " +
          n.to_string() +
          " segments (warm " +
          warm_n.to_string() +
          ")",
        )
      }
    })
  } else {
    run_locked(dir, true, () => {
      let moved = @backend_native.tier_log_dir(dir, cold_dir, ROLL_SIZE, warm_n)
      // An explicit `tier` pins the cold-dir as the directory-level policy
      // (3.6 third round): subsequent maintain/serve passes keep tiering to
      // the same place without the operator repeating the command.
      save_tier_policy(dir, cold_dir, warm_n.to_int64())
      if json {
        println(
          "{\"dry_run\":false,\"moved\":" +
          moved.to_string() +
          ",\"warm\":" +
          warm_n.to_string() +
          ",\"cold_dir\":\"" +
          json_escape_str(cold_dir) +
          "\"}",
        )
      } else {
        println(
          "tiered " + moved.to_string() + " segments cold into " + cold_dir,
        )
      }
    })
  }
}

///|
const ARCHIVE_MAGIC : UInt32 = 0x4D4C4152

///|
fn archive_u32(data : Bytes, pos : Int32) -> UInt32 {
  data.at(pos).to_uint() |
  (data.at(pos + 1).to_uint() << 8) |
  (data.at(pos + 2).to_uint() << 16) |
  (data.at(pos + 3).to_uint() << 24)
}

///|
/// Log data files worth archiving (6.5): the manifest, segment files, every
/// sidecar (.index/.keys/.inv) and the operator policy files (RBAC/TTL/
/// QUOTA) — the same durable set a backup carries, so an extracted archive
/// also restores the configuration.
fn archive_file_names(dir : String) -> Array[String] raise @io.IoError {
  let out : Array[String] = []
  for name in @backend_native.list_dir(dir) {
    if name == "MANIFEST" ||
      name.has_suffix(".log") ||
      name.has_suffix(".log.index") ||
      name.has_suffix(".log.keys") ||
      name.has_suffix(".log.inv") ||
      name == "RBAC" ||
      name == "TTL" ||
      name == "QUOTA" ||
      name == "PARTITION" ||
      name == "TIER" ||
      name == "SCHEMA" ||
      name == "MASK" ||
      name == "META" ||
      name == "AUDIT" ||
      name == "TTL_AUDIT" {
      out.push(name)
    }
  }
  out
}

///|
/// Pack `dir`'s log data files (MANIFEST, segments, sidecars) into the single
/// archive `file` — magic, version, file table, contents, trailing CRC32 — a
/// self-contained artifact that one PUT can place into any object store (3.6).
/// Returns the number of files packed.
fn archive_pack(dir : String, file : String) -> Int32 raise @io.IoError {
  let names = archive_file_names(dir)
  if names.length() == 0 {
    raise @io.IoError::Invalid("no log data files in " + dir)
  }
  let body = @buffer.Buffer::Buffer()
  body.write_uint_le(ARCHIVE_MAGIC)
  body.write_uint_le((1 : UInt32))
  body.write_uint_le(names.length().reinterpret_as_uint())
  for name in names {
    let content = @backend_native.read_file(dir + "/" + name)
    let nb = @utf8.encode(name)
    body.write_uint_le(nb.length().reinterpret_as_uint())
    body.write_bytes(nb)
    body.write_uint_le(content.length().reinterpret_as_uint())
    body.write_bytes(content)
  }
  let bytes = body.to_bytes()
  let out = @buffer.Buffer::Buffer()
  out.write_bytes(bytes)
  out.write_uint_le(@core.crc32(bytes))
  @backend_native.write_file(file, out.to_bytes())
  names.length()
}

///|
/// Parse and validate an archive produced by `archive_pack`: magic, version
/// and the trailing CRC32; returns (name, content) pairs in order. Malformed
/// archives raise `IoError::Invalid` (the CLI-level error type).
fn archive_entries(data : Bytes) -> Array[(String, Bytes)] raise @io.IoError {
  let bad = fn(why : String) -> @io.IoError {
    @io.IoError::Invalid("invalid archive file: " + why)
  }
  let total = data.length()
  if total < 20 {
    raise bad("truncated")
  }
  if archive_u32(data, 0) != ARCHIVE_MAGIC {
    raise bad("bad magic")
  }
  if archive_u32(data, 4) != (1 : UInt32) {
    raise bad("bad version")
  }
  let body_end = total - 4
  let expected = archive_u32(data, body_end)
  let actual = @core.crc32_range(data, 0, body_end)
  if expected != actual {
    raise bad("crc mismatch")
  }
  let count = archive_u32(data, 8).reinterpret_as_int()
  let out : Array[(String, Bytes)] = []
  let mut pos = 12
  let mut i = 0
  while i < count {
    // Entry layout (matching archive_pack): name_len u32, name bytes,
    // content_len u32, content bytes.
    if pos + 4 > body_end {
      raise bad("truncated entry header")
    }
    let name_len = archive_u32(data, pos).reinterpret_as_int()
    if name_len < 0 {
      raise bad("bad name length")
    }
    let name_start = pos + 4
    let len_at = name_start + name_len
    if len_at + 4 > body_end {
      raise bad("truncated entry header")
    }
    let content_len = archive_u32(data, len_at).reinterpret_as_int()
    let content_start = len_at + 4
    if content_len < 0 || content_start + content_len > body_end {
      raise bad("truncated entry")
    }
    let name = bytes_to_string(
      @core.slice(data, name_start, name_start + name_len),
    )
    out.push(
      (name, @core.slice(data, content_start, content_start + content_len)),
    )
    pos = content_start + content_len
    i = i + 1
  }
  if pos != body_end {
    raise bad("trailing garbage")
  }
  out
}

///|
/// Object-storage archive for tiered logs (3.6): pack a directory's log data
/// files into a single self-contained file (CRC32 checked) that one PUT can
/// upload to any object store. `--list` prints the contents; `--extract
/// --into <dir>` restores them into a directory (validated).
fn cmd_archive(
  dir : String,
  file : String,
  list : Bool,
  extract : Bool,
  into : String?,
) -> Unit raise @io.IoError {
  if list {
    let entries = archive_entries(@backend_native.read_file(file))
    for pair in entries {
      println(pair.0 + "  " + pair.1.length().to_string() + " bytes")
    }
    println("(" + entries.length().to_string() + " files)")
    return
  }
  if extract {
    let dst = match into {
      Some(d) => d
      None => raise @io.IoError::Invalid("--extract requires --into <dir>")
    }
    ignore(@backend_native.ensure_dir(dst))
    let entries = archive_entries(@backend_native.read_file(file))
    for pair in entries {
      @backend_native.write_file(dst + "/" + pair.0, pair.1)
      println("extracted " + pair.0)
    }
    return
  }
  let n = archive_pack(dir, file)
  let size = @backend_native.file_size(file)
  println(
    "archived " +
    n.to_string() +
    " file(s) to " +
    file +
    " (" +
    size.to_string() +
    " bytes)",
  )
}

///|
/// Export the whole directory (including tombstones) to a portable record
/// stream file.
fn cmd_export(dir : String, file : String) -> Unit raise @io.IoError {
  // Backup path (6.5): a deliberate full-store copy, so the query guard's
  // timeout and budget are intentionally not applied. The snapshot is still
  // opened under the lock only (4.6 lock scope): the copy itself never
  // blocks ingestion.
  run_read_snapshot(dir, log => {
    let data = log.export_bytes()
    @backend_native.write_file(file, data)
    println("exported " + log.count().to_string() + " records")
  })
}

///|
const B64_ALPHABET : Bytes = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

///|
const HEX_DIGITS : Bytes = b"0123456789abcdef"

///|
/// Base64-encode arbitrary bytes (RFC 4648, with `=` padding).
fn b64_encode(data : Bytes) -> Bytes {
  let out = @buffer.Buffer::Buffer()
  let n = data.length()
  let mut i = 0
  while i + 3 <= n {
    let v = (data.at(i).to_int() << 16) |
      (data.at(i + 1).to_int() << 8) |
      data.at(i + 2).to_int()
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 18) & 63, ((v >> 18) & 63) + 1),
    )
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 12) & 63, ((v >> 12) & 63) + 1),
    )
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 6) & 63, ((v >> 6) & 63) + 1),
    )
    out.write_bytes(@core.slice(B64_ALPHABET, v & 63, (v & 63) + 1))
    i = i + 3
  }
  let rem = n - i
  if rem == 1 {
    let v = data.at(i).to_int() << 16
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 18) & 63, ((v >> 18) & 63) + 1),
    )
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 12) & 63, ((v >> 12) & 63) + 1),
    )
    out.write_bytes(b"==")
  } else if rem == 2 {
    let v = (data.at(i).to_int() << 16) | (data.at(i + 1).to_int() << 8)
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 18) & 63, ((v >> 18) & 63) + 1),
    )
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 12) & 63, ((v >> 12) & 63) + 1),
    )
    out.write_bytes(
      @core.slice(B64_ALPHABET, (v >> 6) & 63, ((v >> 6) & 63) + 1),
    )
    out.write_bytes(b"=")
  }
  out.to_bytes()
}

///|
/// Length of a well-formed UTF-8 sequence starting at `i` (1..4), or 0 when
/// the bytes are not valid UTF-8 (overlong, surrogate, out-of-range or a
/// truncated/invalid continuation).
fn utf8_seq_len_at(data : Bytes, i : Int32) -> Int32 {
  let n = data.length()
  let b0 = data.at(i).to_int()
  if b0 < 128 {
    return 1
  }
  let cont = fn(b : Int32) -> Bool { b >= 128 && b <= 191 }
  if b0 >= 194 && b0 <= 223 {
    if i + 1 < n && cont(data.at(i + 1).to_int()) {
      2
    } else {
      0
    }
  } else if b0 >= 224 && b0 <= 239 {
    if i + 2 < n {
      let b1 = data.at(i + 1).to_int()
      let b2 = data.at(i + 2).to_int()
      if !cont(b1) || !cont(b2) {
        0
      } else if b0 == 224 && b1 < 160 {
        0
      } else if b0 == 237 && b1 > 159 {
        0
      } else {
        3
      }
    } else {
      0
    }
  } else if b0 >= 240 && b0 <= 244 {
    if i + 3 < n {
      let b1 = data.at(i + 1).to_int()
      let b2 = data.at(i + 2).to_int()
      let b3 = data.at(i + 3).to_int()
      if !cont(b1) || !cont(b2) || !cont(b3) {
        0
      } else if b0 == 240 && b1 < 144 {
        0
      } else if b0 == 244 && b1 > 143 {
        0
      } else {
        4
      }
    } else {
      0
    }
  } else {
    0
  }
}

///|
/// Write `data` as a JSON string literal (with surrounding quotes) to `out`.
/// In text mode quotes, backslashes and control characters are escaped and
/// well-formed UTF-8 passes through unchanged; an invalid UTF-8 byte is
/// emitted as `\u00XX` instead of being copied raw, so the output is ALWAYS
/// parseable JSON (a text-mode export of a binary log value used to fail
/// every JSON parser at the raw 0x80+ byte; the byte is preserved as a
/// Latin-1 code point, while base64 mode remains the lossless choice for
/// arbitrary binary). In base64 mode the bytes are base64 encoded first.
fn write_json_string(out : @buffer.Buffer, data : Bytes, b64 : Bool) -> Unit {
  out.write_bytes(b"\"")
  if b64 {
    out.write_bytes(b64_encode(data))
  } else {
    let n = data.length()
    let mut i = 0
    while i < n {
      let b = data.at(i).to_int()
      if b == 34 {
        out.write_bytes(b"\\\"")
      } else if b == 92 {
        out.write_bytes(b"\\\\")
      } else if b == 8 {
        out.write_bytes(b"\\b")
      } else if b == 12 {
        out.write_bytes(b"\\f")
      } else if b == 10 {
        out.write_bytes(b"\\n")
      } else if b == 13 {
        out.write_bytes(b"\\r")
      } else if b == 9 {
        out.write_bytes(b"\\t")
      } else if b < 32 {
        out.write_bytes(b"\\u00")
        out.write_bytes(@core.slice(HEX_DIGITS, b / 16, b / 16 + 1))
        out.write_bytes(@core.slice(HEX_DIGITS, b % 16, b % 16 + 1))
      } else if b < 128 {
        out.write_bytes(@core.slice(data, i, i + 1))
      } else {
        let seq = utf8_seq_len_at(data, i)
        if seq > 0 {
          out.write_bytes(@core.slice(data, i, i + seq))
          i = i + seq - 1
        } else {
          out.write_bytes(b"\\u00")
          out.write_bytes(@core.slice(HEX_DIGITS, b / 16, b / 16 + 1))
          out.write_bytes(@core.slice(HEX_DIGITS, b % 16, b % 16 + 1))
        }
      }
      i = i + 1
    }
  }
  out.write_bytes(b"\"")
}

///|
/// Whether `data` starts with `prefix` byte for byte (CLI-side helper; the
/// core one is private to ttlpolicy).
fn bytes_has_prefix_cli(data : Bytes, prefix : Bytes) -> Bool {
  if data.length() < prefix.length() {
    return false
  }
  let mut i = 0
  while i < prefix.length() {
    if data.at(i) != prefix.at(i) {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Export records as JSON Lines (one self-contained JSON object per line:
/// `offset`, `timestamp`, `kind`, `key`, `value`). The default text
/// mode assumes keys/values are UTF-8 text; pass `base64` as the third
/// argument for a lossless encoding of arbitrary bytes. Optional filters
/// (6.6) narrow the export to a key `--prefix`, a `--match` substring over
/// key/value, or a `--from/--until` timestamp window — a query result can
/// then be handed off in a universally parseable format.
fn cmd_export_jsonl(
  dir : String,
  file : String,
  mode : String,
  prefix : String?,
  match_text : String?,
  from_ts : String?,
  until_ts : String?,
  require_time : Bool,
  level : String?,
  service : String?,
  host : String?,
  trace : String?,
  timeout : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  if mode != "text" && mode != "base64" {
    raise @io.IoError::Invalid("invalid mode: " + mode + " (text|base64)")
  }
  let b64 = mode == "base64"
  let pb : Bytes = match prefix {
    Some(p) => @utf8.encode(p)
    None => b""
  }
  let has_prefix = prefix is Some(_)
  let mb : Bytes = match match_text {
    Some(m) => @utf8.encode(m)
    None => b""
  }
  let has_match = match_text is Some(_)
  let level_b : Bytes? = match level {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let service_b : Bytes? = match service {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let host_b : Bytes? = match host {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let trace_b : Bytes? = match trace {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let has_schema = level is Some(_) ||
    service is Some(_) ||
    host is Some(_) ||
    trace is Some(_)
  // Forced time range (4.3): without `--from` the export degrades to the
  // default window (last 24h); `--from 0` is an explicit full-history
  // export; `--require-time` rejects the unbounded form.
  let (lo_ts, hi_ts) = scan_time_bounds(
    "export-jsonl", from_ts, until_ts, require_time, json,
  )
  let qg = scan_query_guard(dir, timeout)
  let sg : ScanGuard = { qg, seen: 0, win_bytes: 0, abort: None, }
  run_read_snapshot(dir, log => {
    let scope = active_scope(dir)
    // An explicitly requested prefix outside the role's scope is a denial,
    // not an empty export (6.1: 越权访问被明确拒绝).
    if has_prefix && !scope_allows_key(scope, pb) {
      record_scope_denied(dir, "export-jsonl", pb)
      raise @io.IoError::Invalid(
        "permission denied: prefix '" +
        bytes_to_string(pb) +
        "' is outside the role's data scope",
      )
    }
    // Stream the export in bounded chunks: materializing every line in one
    // Buffer made a long-retention export O(file size) in memory. Lines are
    // appended to a temp file and renamed into place only after the whole
    // pass succeeds, so a failed/aborted export never leaves a partial file
    // that looks complete.
    let tmp = file + ".tmp." + now_ms().to_string()
    @backend_native.write_file(tmp, b"")
    let mut buf = @buffer.Buffer::Buffer()
    let mut chunk_rows = 0
    let mut write_failed = false
    let mut count = 0
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      if !scope_allows_key(scope, rec.key) {
        return true
      }
      if has_prefix && !bytes_has_prefix_cli(rec.key, pb) {
        return true
      }
      if has_schema {
        let fields = ctx_value_fields(rec.value)
        if !@core.schema_matches(
            fields,
            rec.key,
            rec.value,
            level_b,
            service_b,
            host_b,
            trace_b,
            (None : Bytes?),
          ) {
          return true
        }
      }
      if has_match &&
        !@core.bytes_contains(rec.key, mb) &&
        !@core.bytes_contains(rec.value, mb) {
        return true
      }
      if !scan_ts_allows(rec.timestamp, lo_ts, hi_ts) {
        return true
      }
      if !sg.tick(rec.key.length(), rec.value.length()) {
        return false
      }
      buf.write_bytes(b"{\"offset\":")
      buf.write_bytes(@utf8.encode(rec.offset.to_string()))
      buf.write_bytes(b",\"timestamp\":")
      buf.write_bytes(@utf8.encode(rec.timestamp.to_string()))
      buf.write_bytes(b",\"kind\":")
      buf.write_bytes(if rec.is_delete() { b"\"delete\"" } else { b"\"put\"" })
      buf.write_bytes(b",\"key\":")
      write_json_string(buf, rec.key, b64)
      buf.write_bytes(b",\"value\":")
      write_json_string(buf, rec.value, b64)
      buf.write_bytes(b"}\n")
      count = count + 1
      chunk_rows = chunk_rows + 1
      if chunk_rows >= 2048 {
        chunk_rows = 0
        let appended : Bool = match
          (Some(@backend_native.append_file(tmp, buf.to_bytes())) catch {
            _ => None
          }) {
          Some(_) => true
          None => false
        }
        if appended {
          buf = @buffer.Buffer::Buffer()
          true
        } else {
          write_failed = true
          false
        }
      } else {
        true
      }
    })
    if write_failed {
      ignore(@backend_native.remove_file(tmp))
      raise @io.IoError::Invalid("export write failed: " + file)
    }
    if chunk_rows > 0 {
      let tail_ok : Bool = match
        (Some(@backend_native.append_file(tmp, buf.to_bytes())) catch {
          _ => None
        }) {
        Some(_) => true
        None => false
      }
      if !tail_ok {
        ignore(@backend_native.remove_file(tmp))
        raise @io.IoError::Invalid("export write failed: " + file)
      }
    }
    // Budget abort must not leave a partial file behind as a "completed"
    // export.
    match sg.abort {
      Some(m) => {
        ignore(@backend_native.remove_file(tmp))
        raise @io.IoError::Invalid(m)
      }
      None => ()
    }
    ignore(@backend_native.rename_file(tmp, file))
    if json {
      // Machine-readable export report (M216): the verification facts a
      // consumer needs to assert on — how many records the file holds, the
      // resolved epoch-ms window, and the mode — so the parseability of the
      // produced file can be checked programmatically. Unbounded ends report
      // null (6.6): the raw sentinels (0 / i64 max) parse back as 1970 or a
      // meaningless far future under every downstream ms parser.
      let from_json = if lo_ts > 0 { lo_ts.to_string() } else { "null" }
      let until_json = if hi_ts < TS_MAX { hi_ts.to_string() } else { "null" }
      println(
        "{\"exported\":" +
        count.to_string() +
        ",\"file\":\"" +
        json_escape_str(file) +
        "\",\"mode\":\"" +
        mode +
        "\",\"window_from\":" +
        from_json +
        ",\"window_until\":" +
        until_json +
        "}",
      )
    } else {
      println("exported " + count.to_string() + " records")
    }
  })
}

///|
/// Import records from a file produced by `export` into a log directory.
fn cmd_import(dir : String, file : String) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let data = @backend_native.read_file(file)
    let log = open_log(dir)
    // import_bytes APPENDS after the existing offset space (unlike the
    // compact-style rewrites), so committed cursors stay valid and no
    // renumbering warning belongs here — the old one described a rewrite
    // that never happens.
    let n = log.import_bytes(data)
    @backend_native.flush_meta(dir, log)
    println("imported " + n.to_string() + " records")
    close_log(log)
    // 6.2: imported records land inside tenant scopes without passing the
    // write path, so refresh the storage ledgers right away instead of
    // leaving them understated until the next compact.
    quota_recalc_storage_quiet(dir)
  })
}

///|
/// Compliance purge (6.6): delete every live record whose key starts with
/// `prefix` — the erasure path for a data subject's records. With
/// `--into <file>` the matching records are first exported as JSONL (a
/// universally parseable retention copy), then tombstones are written and
/// the directory is physically compacted, so the erased records and their
/// tombstones are gone from disk. The sweep afterwards verifies zero
/// remaining matches and the report states `PURGE status=ok|fail`.
/// Offsets are renumbered by the compaction (cursors need resetting).
fn cmd_purge(
  dir : String,
  prefix : String,
  into : String?,
  json : Bool,
  all : Bool,
) -> Unit raise @io.IoError {
  run_locked(dir, true, () => {
    let scope = active_scope(dir)
    let pb = @utf8.encode(prefix)
    // 6.6 + 6.1: a scoped tenant may erase only its own prefix; an unscoped
    // role may run an explicit prefix, and an empty prefix (whole index)
    // only with the explicit --all confirmation — never by accident.
    if prefix.length() == 0 {
      if scope is Some(_) {
        raise @io.IoError::Invalid(
          "permission denied: a scoped role must give a non-empty purge prefix",
        )
      }
      if !all {
        raise @io.IoError::Invalid(
          "empty prefix would erase the whole index; pass --all to confirm, or give a prefix",
        )
      }
    } else if !scope_allows_key(scope, pb) {
      record_scope_denied(dir, "purge", pb)
      raise @io.IoError::Invalid(
        "permission denied: prefix '" +
        prefix +
        "' is outside the role's data scope",
      )
    }
    let log = open_log(dir)
    let now = now_ms()
    // The compliance copy is streamed to a temp file in bounded chunks: a
    // subject can own a large share of the store, and buffering every matching
    // line in memory made purging such a subject O(matched bytes). Nothing is
    // erased until the copy is complete and renamed into place.
    let export_tmp : String? = match into {
      Some(file) => {
        let t = file + ".tmp." + now.to_string()
        @backend_native.write_file(t, b"")
        Some(t)
      }
      None => None
    }
    let mut buf = @buffer.Buffer::Buffer()
    let mut exported = 0
    let mut export_rows = 0
    let mut export_failed = false
    let mut matched_records = 0
    let keys : Array[Bytes] = []
    let key_set : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
    // Sweep once: retention copy and key collection over the live records.
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      if !rec.is_delete() &&
        scope_allows_key(scope, rec.key) &&
        (pb.length() == 0 || scope_allows_key(Some(pb), rec.key)) {
        matched_records = matched_records + 1
        match into {
          Some(_) => {
            buf.write_bytes(b"{\"offset\":")
            buf.write_bytes(@utf8.encode(rec.offset.to_string()))
            buf.write_bytes(b",\"timestamp\":")
            buf.write_bytes(@utf8.encode(rec.timestamp.to_string()))
            buf.write_bytes(b",\"kind\":")
            buf.write_bytes(
              if rec.is_delete() {
                b"\"delete\""
              } else {
                b"\"put\""
              },
            )
            buf.write_bytes(b",\"key\":")
            write_json_string(buf, rec.key, false)
            buf.write_bytes(b",\"value\":")
            write_json_string(buf, rec.value, false)
            buf.write_bytes(b"}\n")
            exported = exported + 1
            export_rows = export_rows + 1
            if export_rows >= 2048 {
              export_rows = 0
              match export_tmp {
                Some(t) => {
                  let appended : Bool = match
                    (Some(@backend_native.append_file(t, buf.to_bytes())) catch {
                      _ => None
                    }) {
                    Some(_) => true
                    None => false
                  }
                  if appended {
                    buf = @buffer.Buffer::Buffer()
                  } else {
                    export_failed = true
                    return false
                  }
                }
                None => ()
              }
            }
          }
          None => ()
        }
        match key_set.get(rec.key) {
          Some(_) => ()
          None => {
            key_set.set(rec.key, 1)
            keys.push(rec.key)
          }
        }
      }
      true
    })
    match export_tmp {
      Some(t) => {
        if !export_failed && export_rows > 0 {
          let tail_ok : Bool = match
            (Some(@backend_native.append_file(t, buf.to_bytes())) catch {
              _ => None
            }) {
            Some(_) => true
            None => false
          }
          if !tail_ok {
            export_failed = true
          }
        }
        if export_failed {
          ignore(@backend_native.remove_file(t))
          raise @io.IoError::Invalid("purge export write failed: " + t)
        }
        let dest = match into {
          Some(file) => file
          None => t
        }
        if !@backend_native.rename_file(t, dest) {
          ignore(@backend_native.remove_file(t))
          raise @io.IoError::Invalid("purge export write failed: " + dest)
        }
      }
      None => ()
    }
    // Erase: tombstone every matched key, then physically compact so the
    // records and their tombstones leave the segment files. Compaction
    // renumbers the offset space from 0 unconditionally (it replays the
    // live snapshot), so committed consumer cursors must go with it (6.6
    // eighth pass): a surviving position points past the new end and the
    // consumer silently skips the renumbered remainder plus every record
    // written after it — the purge report used to claim `cursors_reset:true`
    // without touching a single cursor file, so a compliance erase quietly
    // blinded the very consumers that were still running. With no matched
    // keys there are no tombstones to reclaim and compaction is skipped
    // entirely: the offset space, and every cursor, stay untouched.
    let mut cursors_cleared = 0
    // Same renumbering rule as compact: the DEDUP rows carry offsets that no
    // longer identify their records, so drop the sidecar (the embedded
    // __uid= markers rebuild it) rather than let crash recovery trust a stale
    // maximum offset.
    let mut dedup_cleared = false
    let mut live = 0
    if keys.length() > 0 {
      ignore(log.delete_many(keys, now))
      live = log.compact(on_drop=seg => {
        @backend_native.remove_segment_files(dir, seg.base_offset)
        seg.writer.close()
      })
      cursors_cleared = @backend_native.clear_cursor_files(dir)
      dedup_cleared = @backend_native.remove_file(dir + "/" + DEDUP_FILE)
    } else {
      // Same definition compact reports: the live (non-deleted, latest) view.
      live = log.snapshot().length()
    }
    @backend_native.flush_meta(dir, log)
    // Verify (6.6): after compaction nothing matching the prefix remains.
    let mut remaining = 0
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      if !rec.is_delete() &&
        scope_allows_key(scope, rec.key) &&
        (pb.length() == 0 || scope_allows_key(Some(pb), rec.key)) {
        remaining = remaining + 1
      }
      true
    })
    close_log(log)
    let status = if remaining == 0 { "ok" } else { "fail" }
    if json {
      let into_json = match into {
        Some(file) => ",\"into\":\"" + json_escape_str(file) + "\""
        None => ""
      }
      println(
        "{\"status\":\"" +
        status +
        "\",\"prefix\":\"" +
        json_escape_str(prefix) +
        "\",\"all\":" +
        (if all { "true" } else { "false" }) +
        into_json +
        ",\"exported\":" +
        exported.to_string() +
        ",\"deleted_keys\":" +
        keys.length().to_string() +
        ",\"deleted_records\":" +
        matched_records.to_string() +
        ",\"compacted_live\":" +
        live.to_string() +
        ",\"remaining\":" +
        remaining.to_string() +
        ",\"cursors_cleared\":" +
        cursors_cleared.to_string() +
        ",\"dedup_cleared\":" +
        (if dedup_cleared { "true" } else { "false" }) +
        "}",
      )
    } else {
      println("PURGE status=" + status)
      println(
        "prefix: " +
        (if prefix.length() == 0 { "(whole index)" } else { prefix }),
      )
      match into {
        Some(file) =>
          println(
            "exported: " +
            exported.to_string() +
            " records -> " +
            file +
            " (parseable JSONL retention copy)",
          )
        None => ()
      }
      println(
        "deleted: keys=" +
        keys.length().to_string() +
        " records=" +
        matched_records.to_string(),
      )
      println("compacted: live_records=" + live.to_string())
      println(
        "verified: remaining=" +
        remaining.to_string() +
        " (prefix scan after physical compaction)",
      )
      if keys.length() > 0 {
        println(
          "cursors cleared: " +
          cursors_cleared.to_string() +
          " file(s) (offset space renumbered by compaction; consumers restart from 0)",
        )
      }
      if dedup_cleared {
        println(
          "dedup index cleared: renumbered offsets no longer match its rows (rebuilt from the log on the next dedup run)",
        )
      }
    }
    quota_recalc_storage_quiet(dir)
    // A purge whose post-compaction sweep still finds a matching record is a
    // failed compliance erase; the report says status=fail, but an automated
    // erasure run also needs a non-zero exit so it cannot be recorded as
    // successful.
    if remaining != 0 {
      @backend_native.exit_process(1)
    }
  })
}

///|
/// Take a physical backup of `src` into the empty directory `dst`: hold the
/// exclusive lock, flush data and metadata, then copy the segment files,
/// sidecars and manifest. Offsets are preserved, so the restored copy
/// continues where the source stopped and committed cursor positions remain
/// meaningful against it.
fn cmd_backup(
  src : String,
  dst : String,
  json : Bool,
) -> Unit raise @io.IoError {
  run_locked(src, true, () => {
    let log = open_log(src)
    log.flush()
    @backend_native.flush_meta(src, log)
    close_log(log)
    let n = @backend_native.backup_log_dir(src, dst)
    let names = @backend_native.list_dir(dst) catch { _ => [] }
    let mut files = 0
    let mut bytes : Int64 = 0
    for name in names {
      if name == "SELFMON" {
        continue
      }
      let s = @backend_native.file_size(dst + "/" + name)
      if s >= 0 {
        files = files + 1
        bytes = bytes + s
      }
    }
    let (idx_files, idx_bytes) = drill_sidecar_stats(dst)
    let thresholds = if @backend_native.file_exists(dst + "/SELFMON/thresholds") {
      "present"
    } else {
      "absent"
    }
    if json {
      println(
        "{\"segments\":" +
        n.to_string() +
        ",\"files\":" +
        files.to_string() +
        ",\"bytes\":" +
        bytes.to_string() +
        ",\"index_files\":" +
        idx_files.to_string() +
        ",\"index_bytes\":" +
        idx_bytes.to_string() +
        ",\"selfmon_thresholds\":\"" +
        thresholds +
        "\",\"dst\":\"" +
        json_escape_str(dst) +
        "\"}",
      )
    } else {
      println(
        "backed up " +
        n.to_string() +
        " segments to " +
        dst +
        " (files=" +
        files.to_string() +
        " bytes=" +
        bytes.to_string() +
        " index_files=" +
        idx_files.to_string() +
        " index_bytes=" +
        idx_bytes.to_string() +
        " selfmon_thresholds=" +
        thresholds +
        ")",
      )
    }
  })
}

///|
/// Restore a backup made by `backup` into the empty directory `dst`, then
/// verify the restored copy (fast mode) so a silently corrupt backup is
/// caught before it is put into service.
fn cmd_restore(
  src : String,
  dst : String,
  json : Bool,
) -> Unit raise @io.IoError {
  let n = @backend_native.restore_log_dir(src, dst)
  let mut verify_ok = true
  run_locked(dst, false, () => {
    let log = open_log(dst)
    let report = log.verify_fast()
    verify_ok = report.first_bad_offset is None &&
      report.first_bad_checksum is None
    if json {
      println(
        "{\"segments\":" +
        n.to_string() +
        ",\"dst\":\"" +
        json_escape_str(dst) +
        "\",\"verify\":{\"segments\":" +
        report.segments.to_string() +
        ",\"records\":" +
        report.records.to_string() +
        ",\"status\":\"" +
        (if verify_ok { "ok" } else { "fail" }) +
        "\"}}",
      )
    } else {
      println("restored " + n.to_string() + " segments to " + dst)
      print_verify(report)
    }
    close_log(log)
  })
  // 6.5 fifth pass: the restored copy carries the accountability trail of its
  // own recovery. The dispatch-level audit used to write args[2] — the
  // BACKUP directory — which polluted a read-only snapshot (its AUDIT and
  // pin log moved past the backup point, so a second restore materialized
  // the first restore's own event) while the directory that was actually
  // brought back had no "was restored" trace of its own. Written after the
  // restore completes instead: the trail and anchor log copied from the
  // backup continue with this event, so a failover takeover is traceable on
  // the copy that took over. Always recorded, like `rbac init` — a restore
  // bootstraps the target, whose audit-enablement state arrives with the
  // backup itself.
  audit_log(dst, audit_actor(dst), "restore", "allow", "from " + src)
  // A restored copy that cannot pass its own verify is not a successful
  // recovery: the restore command used to print verify status=fail and still
  // exit 0, so a scripted recovery would promote a corrupt copy. The audit
  // event above still records the attempt; the non-zero exit marks the
  // outcome for the operator/scheduler.
  if !verify_ok {
    @backend_native.exit_process(1)
  }
}

///|
/// Remove a directory tree (contents first, then the directory itself);
/// best effort — cleanup failures never break a drill.
fn remove_tree(path : String) -> Unit {
  let names = @backend_native.list_dir(path) catch { _ => [] }
  for name in names {
    let child = path + "/" + name
    // Recurse into directories (e.g. SELFMON/thresholds); a plain file or an
    // empty directory reports no children, so remove_file handles it.
    let children = @backend_native.list_dir(child) catch { _ => [] }
    if children.length() > 0 {
      remove_tree(child)
    } else {
      ignore(@backend_native.remove_file(child))
    }
  }
  ignore(@backend_native.remove_file(path))
}

///|
/// Configuration-consistency check for a recovery drill (6.5): across the
/// policy files the result is "absent" when neither side carries any,
/// "ok" when every present policy matches byte for byte, and "mismatch"
/// otherwise — a diverging policy would silently change retention or
/// access behavior on the restored copy.

///|
/// Count and byte size of index sidecars (`.log.inv`/`.log.index`/`.log.keys`)
/// for the recovery drill (6.5): the restored copy must carry the same index
/// footprint as the source, otherwise "index backup" was silently lossy.
fn drill_sidecar_stats(dir : String) -> (Int32, Int64) {
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let mut files = 0
  let mut bytes : Int64 = 0
  for name in names {
    if name.has_suffix(".log.inv") ||
      name.has_suffix(".log.index") ||
      name.has_suffix(".log.keys") {
      files = files + 1
      let s = @backend_native.file_size(dir + "/" + name)
      if s > 0 {
        bytes = bytes + s
      }
    }
  }
  (files, bytes)
}

///|
/// Sidecar file names of `dir` (`.log.inv`/`.log.index`/`.log.keys`) for the
/// drill's content reconciliation.
fn drill_sidecar_names(dir : String) -> Array[String] {
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let out : Array[String] = []
  for name in names {
    if name.has_suffix(".log.inv") ||
      name.has_suffix(".log.index") ||
      name.has_suffix(".log.keys") {
      out.push(name)
    }
  }
  out
}

///|
/// Byte-for-byte sidecar reconciliation (6.5): comparing only the file count
/// and total bytes let a restored index file that was replaced with different
/// bytes of the same size pass as "index ok" — a drill that proves the index
/// backup is lossless must compare the content, not just its footprint.
fn drill_sidecar_check(bak : String, rst : String) -> Bool {
  let src_names = drill_sidecar_names(bak)
  let dst_names = drill_sidecar_names(rst)
  if src_names.length() != dst_names.length() {
    return false
  }
  for name in src_names {
    if !@backend_native.file_exists(rst + "/" + name) {
      return false
    }
    if @backend_native.read_file(bak + "/" + name) !=
      @backend_native.read_file(rst + "/" + name) {
      return false
    }
  }
  true
}

///|
/// File names of the audit trail inside `dir` (6.5): the live `AUDIT` plus
/// its rotated `AUDIT.N` siblings. These travel with a backup, so a recovery
/// drill can reconcile the restored copy's accountability history.
/// `AUDIT.head` (the 6.3 fourth-pass tail anchor) travels with the backup
/// too, but it is not a chain file — it must not enter the drill's chain
/// walk, which would read `rows=...` lines as (invalid) events.
fn drill_audit_names(dir : String) -> Array[String] {
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let found : Array[String] = []
  for name in names {
    if name == "AUDIT" ||
      (name.has_prefix("AUDIT.") && !name.has_suffix(".head")) {
      found.push(name)
    }
  }
  found
}

///|
/// Audit-trail file names for DRILL RECONCILIATION (6.5 fifth pass): the
/// chain-walk set above deliberately excludes the `AUDIT.head` pin logs
/// (their `size=`/`tail=` lines are not chain rows), but the reconciliation
/// must still cover them — the pin log is what makes the restored trail's
/// tail provable (6.3 fourth pass), so a backup that lost it must not read
/// as a clean drill. Byte-for-byte against the restored copy, same as the
/// trail files.
fn drill_audit_recon_names(dir : String) -> Array[String] {
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let found : Array[String] = []
  for name in names {
    if name == "AUDIT" || name.has_prefix("AUDIT.") {
      found.push(name)
    }
  }
  found
}

///|
/// Count and byte size of the audit trail files inside `dir` (6.5): the
/// reconciliation set including the pin logs — the report shows the full
/// accountability footprint the backup carries.
fn drill_audit_stats(dir : String) -> (Int32, Int64) {
  let mut files = 0
  let mut bytes : Int64 = 0
  for name in drill_audit_recon_names(dir) {
    files = files + 1
    let s = @backend_native.file_size(dir + "/" + name)
    if s > 0 {
      bytes = bytes + s
    }
  }
  (files, bytes)
}

///|
/// Audit-trail reconciliation for a recovery drill (6.5): "absent" when the
/// backup carries no audit files, "ok" when the restored copy carries the
/// identical set byte for byte, and "mismatch" otherwise — a lost rotation,
/// a truncated trail or a dropped pin log would silently drop the
/// accountability history (or its tail provability) that a disaster
/// recovery is supposed to preserve.
fn drill_audit_check(bak : String, rst : String) -> String {
  let src_names = drill_audit_recon_names(bak)
  let dst_names = drill_audit_recon_names(rst)
  if src_names.length() == 0 && dst_names.length() == 0 {
    return "absent"
  }
  if src_names.length() != dst_names.length() {
    return "mismatch"
  }
  for name in src_names {
    let dst_has = @backend_native.file_exists(rst + "/" + name)
    if !dst_has {
      return "mismatch"
    }
    let a = @backend_native.read_file(bak + "/" + name)
    let b = @backend_native.read_file(rst + "/" + name)
    if a != b {
      return "mismatch"
    }
  }
  "ok"
}

///|
/// Whether every audit file of `dir` still walks a clean `prev` chain (6.5):
/// the drill verifies the restored copy's trail end to end, since a
/// byte-identical set with a broken link would mean the history was
/// rewritten rather than preserved.
fn drill_audit_chain_ok(dir : String) -> Bool {
  for name in drill_audit_names(dir) {
    if audit_chain_check_file(dir + "/" + name) != (-1 : Int32) {
      return false
    }
  }
  true
}

///|
/// Idempotency-state reconciliation for a recovery drill (6.5): the batch-id
/// ledger `BATCHES` has no embedded copy inside the segments (unlike dedup
/// ids, which rebuild from `__uid=` markers), so a lost ledger would let
/// already-confirmed batches replay as duplicate data. "absent" when the
/// backup carries none, "ok" when the restored copy matches byte for byte.
fn drill_batches_check(bak : String, rst : String) -> String {
  let src_has = @backend_native.file_exists(bak + "/BATCHES")
  let dst_has = @backend_native.file_exists(rst + "/BATCHES")
  if !src_has && !dst_has {
    return "absent"
  }
  if src_has && dst_has {
    let a = @backend_native.read_file(bak + "/BATCHES")
    let b = @backend_native.read_file(rst + "/BATCHES")
    if a == b {
      "ok"
    } else {
      "mismatch"
    }
  } else {
    "mismatch"
  }
}

///|
fn drill_config_check(dir : String, rst : String) -> String {
  let files = [
    "RBAC", "TTL", "QUOTA", "PARTITION", "SCHEMA", "TIER", "MASK", "META", "SELFMON/thresholds",
  ]
  let mut result = "absent"
  for f in files {
    let src_has = @backend_native.file_exists(dir + "/" + f)
    let dst_has = @backend_native.file_exists(rst + "/" + f)
    let state = if src_has && dst_has {
      let a = @backend_native.read_file(dir + "/" + f)
      let b = @backend_native.read_file(rst + "/" + f)
      if a == b {
        "ok"
      } else {
        "mismatch"
      }
    } else if src_has || dst_has {
      "mismatch"
    } else {
      "absent"
    }
    if state == "mismatch" {
      result = "mismatch"
    } else if state == "ok" && result == "absent" {
      result = "ok"
    }
  }
  result
}

///|
/// One-key recovery drill (6.5): back `dir` up into a scratch directory,
/// restore it into a second one, then reconcile the restored copy against
/// the **backup snapshot** — fast-verify, record count/offset agreement,
/// first/last record spot reads, policy files, index sidecars, the audit
/// trail and the batch-id ledger — proving a real restore succeeds end to
/// end. The live directory is only touched during the backup pass under
/// its exclusive lock; reconciliation never reads it, so a drill stays
/// green while producers keep appending after the snapshot was taken (a
/// live-directory baseline used to flip `DRILL status` to fail whenever a
/// concurrent write landed between the two passes) and writes are never
/// blocked by the reconciliation phase. Scratch directories are removed
/// unless `--keep`.
fn cmd_drill(dir : String, keep : Bool, json : Bool) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  let bak = dir + ".drill-backup"
  let rst = dir + ".drill-restore"
  remove_tree(bak)
  remove_tree(rst)
  let mut backup_files = 0
  let mut restored_segs = 0
  let mut verify_status = "fail"
  let mut verify_records = -1
  let mut src_records = -1
  let mut match_ok = false
  let mut config_status = "absent"
  let mut audit_status = "absent"
  let mut audit_files = 0
  let mut audit_bytes : Int64 = 0
  let mut audit_chain_ok = true
  let mut batches_status = "absent"
  let mut spot_ok = false
  let mut records_ok = false
  let mut records_checked : Int64 = 0
  let mut index_ok = false
  let mut src_index_files = 0
  let mut src_index_bytes : Int64 = 0
  let mut rst_index_files = 0
  let mut rst_index_bytes : Int64 = 0

  // 1. Backup: flush data and metadata, then copy the durable set under the
  // exclusive lock.
  run_locked(dir, true, () => {
    let log = open_log(dir)
    log.flush()
    @backend_native.flush_meta(dir, log)
    close_log(log)
    ignore(@backend_native.backup_log_dir(dir, bak))
    let mut bf = 0
    let bnames = @backend_native.list_dir(bak) catch { _ => [] }
    for name in bnames {
      if name != "SELFMON" && @backend_native.file_size(bak + "/" + name) >= 0 {
        bf = bf + 1
      }
    }
    backup_files = bf
  })

  // 2. Restore into the scratch directory (empty by construction).
  restored_segs = @backend_native.restore_log_dir(bak, rst)

  // 3. Verify and reconcile against the backup snapshot. Both scratch
  // directories are drill-private, so this runs without any directory
  // lock on the source — writes that land in the source after the backup
  // pass (snapshot taken, producer resumes) cannot flip the result.
  let src_log = open_log(bak)
  src_records = src_log.count()
  let src_next = src_log.next_offset()
  let first_src = src_log.get((0 : UInt64))
  let last_src = if src_next > (0 : UInt64) {
    src_log.get(src_next - (1 : UInt64))
  } else {
    None
  }
  let rst_log = open_log(rst)
  let report = rst_log.verify_fast()
  verify_records = report.records
  let verify_ok = report.first_bad_offset is None &&
    report.first_bad_checksum is None
  let next_ok = rst_log.next_offset() == src_next
  let first_rst = rst_log.get((0 : UInt64))
  let last_rst = if src_next > (0 : UInt64) {
    rst_log.get(src_next - (1 : UInt64))
  } else {
    None
  }
  let spot = match (first_src, first_rst, last_src, last_rst) {
    (Some(a), Some(b), Some(c), Some(d)) =>
      a.key == b.key &&
      a.value == b.value &&
      c.key == d.key &&
      c.value == d.value
    (None, None, None, None) => true
    _ => false
  }
  spot_ok = spot
  // Full record reconciliation (6.5 sixth pass): first/last spot reads and a
  // segment-level verify cannot see a middle payload byte flipped in an
  // uncompressed segment (no per-record CRC, no stored segment checksum), so
  // a restore that copied a record wrong still reported a clean drill. Walk
  // every snapshot record and compare it with the restored copy at the same
  // offset.
  let mut full_records_ok = true
  src_log.for_each_while((0 : UInt64), src_next, rec => {
    let other : @core.Record? = rst_log.get(rec.offset) catch {
      _ => (None : @core.Record?)
    }
    match other {
      Some(other) =>
        if rec.key == other.key &&
          rec.value == other.value &&
          rec.timestamp == other.timestamp &&
          rec.is_delete() == other.is_delete() {
          records_checked = records_checked + 1
          true
        } else {
          full_records_ok = false
          false
        }
      None => {
        full_records_ok = false
        false
      }
    }
  })
  records_ok = full_records_ok && records_checked == src_records.to_int64()
  let data_ok = verify_ok &&
    next_ok &&
    verify_records == src_records &&
    spot &&
    records_ok
  config_status = drill_config_check(bak, rst)
  audit_status = drill_audit_check(bak, rst)
  let (a_f, a_b) = drill_audit_stats(bak)
  audit_files = a_f
  audit_bytes = a_b
  audit_chain_ok = drill_audit_chain_ok(rst)
  batches_status = drill_batches_check(bak, rst)
  let (s_if, s_ib) = drill_sidecar_stats(bak)
  let (r_if, r_ib) = drill_sidecar_stats(rst)
  src_index_files = s_if
  src_index_bytes = s_ib
  rst_index_files = r_if
  rst_index_bytes = r_ib
  index_ok = drill_sidecar_check(bak, rst)
  match_ok = data_ok &&
    config_status != "mismatch" &&
    index_ok &&
    audit_status != "mismatch" &&
    audit_chain_ok &&
    batches_status != "mismatch"
  verify_status = if data_ok { "ok" } else { "fail" }
  close_log(src_log)
  close_log(rst_log)

  let status = if match_ok { "ok" } else { "fail" }
  if json {
    // Machine-readable drill report (6.5 fourth round): same facts as the
    // text view, one JSON object on stdout so scheduled drills can assert
    // on status instead of screen-scraping.
    if !keep {
      remove_tree(bak)
      remove_tree(rst)
    }
    println(
      "{\"status\":\"" +
      status +
      "\",\"backup\":{\"files\":" +
      backup_files.to_string() +
      ",\"path\":\"" +
      json_escape_str(bak) +
      "\"},\"restore\":{\"segments\":" +
      restored_segs.to_string() +
      ",\"path\":\"" +
      json_escape_str(rst) +
      "\"},\"verify\":{\"status\":\"" +
      verify_status +
      "\",\"records\":" +
      verify_records.to_string() +
      ",\"snapshot_records\":" +
      src_records.to_string() +
      ",\"spot_read\":" +
      (if spot_ok { "true" } else { "false" }) +
      ",\"records_match\":" +
      (if records_ok { "true" } else { "false" }) +
      ",\"records_checked\":" +
      records_checked.to_string() +
      "},\"config\":\"" +
      config_status +
      "\",\"audit\":{\"files\":" +
      audit_files.to_string() +
      ",\"bytes\":" +
      audit_bytes.to_string() +
      ",\"status\":\"" +
      audit_status +
      "\",\"chain\":\"" +
      (if audit_chain_ok { "ok" } else { "broken" }) +
      "\"},\"idempotency\":{\"batches\":\"" +
      batches_status +
      "\"},\"index\":{\"files\":" +
      src_index_files.to_string() +
      ",\"bytes\":" +
      src_index_bytes.to_string() +
      ",\"restored_files\":" +
      rst_index_files.to_string() +
      ",\"restored_bytes\":" +
      rst_index_bytes.to_string() +
      ",\"status\":\"" +
      (if index_ok { "ok" } else { "mismatch" }) +
      "\"},\"cleanup\":\"" +
      (if keep { "kept" } else { "removed" }) +
      "\"}",
    )
    // A failed drill must fail the scheduler that runs it: reconciliation
    // mismatches used to print status=fail and exit 0.
    if !match_ok {
      @backend_native.exit_process(1)
    }
    return
  }
  println("DRILL status=" + status)
  println("backup: files=" + backup_files.to_string() + " path=" + bak)
  println("restore: segments=" + restored_segs.to_string() + " path=" + rst)
  println(
    "verify: " +
    verify_status +
    " records=" +
    verify_records.to_string() +
    " snapshot_records=" +
    src_records.to_string() +
    " spot_read=" +
    (if spot_ok { "ok" } else { "fail" }) +
    " records_match=" +
    (if records_ok { "ok" } else { "fail" }) +
    " records_checked=" +
    records_checked.to_string(),
  )
  println("config: " + config_status)
  println(
    "audit: files=" +
    audit_files.to_string() +
    " bytes=" +
    audit_bytes.to_string() +
    " status=" +
    audit_status +
    " chain=" +
    (if audit_chain_ok { "ok" } else { "broken" }),
  )
  println("idempotency: batches=" + batches_status)
  println(
    "index: files=" +
    src_index_files.to_string() +
    " bytes=" +
    src_index_bytes.to_string() +
    " restored_files=" +
    rst_index_files.to_string() +
    " restored_bytes=" +
    rst_index_bytes.to_string() +
    " status=" +
    (if index_ok { "ok" } else { "mismatch" }),
  )
  if !keep {
    remove_tree(bak)
    remove_tree(rst)
    println("cleanup: scratch removed (use --keep to inspect)")
  } else {
    println("cleanup: kept (" + bak + ", " + rst + ")")
  }
  if !match_ok {
    // Same exit-code contract as the JSON view: a failed recovery drill is a
    // non-zero outcome for cron/on-call scripts.
    @backend_native.exit_process(1)
  }
}

///|
/// Poll interval for `replicate --follow`, overridable with
/// `MOONLOG_REPLICATE_INTERVAL`.
fn replicate_interval_ms() -> Int32 raise @io.IoError {
  match @env.get_env_var("MOONLOG_REPLICATE_INTERVAL") {
    Some(v) => {
      let w : Int32 = @string.parse_int(v) catch { _ => 200 }
      if w >= 1 {
        w
      } else {
        // Same busy-poll hazard as the follow interval: the mirror loop
        // polls its source on this cadence, and a non-positive delay turns
        // the idle 200ms wait into a while-true scan on every follower and
        // every ha-watch-adjacent deployment.
        raise @io.IoError::Invalid(
          "replicate interval must be >= 1ms: " +
          w.to_string() +
          " (check MOONLOG_REPLICATE_INTERVAL)",
        )
      }
    }
    None => 200
  }
}

///|
/// One replicate pass: flush the source's data and metadata, then
/// incrementally mirror it into `dst`. Returns the number of segments copied.
/// A missing source fails the pass **without** recreating it — `ensure_dir`
/// would otherwise silently rebuild an empty primary and the following
/// backup pass would then prune the replica down to that empty state,
/// destroying the failover copy.

///|
/// Directory role marker used by the HA helpers (3.5): `<dir>/HA_STATE` with
/// `role=primary|standby`, `switched_at=<ms>`, `switched_from=<path>`.
const HA_STATE_FILE : String = "HA_STATE"

///|
fn ha_state_path(dir : String) -> String {
  dir + "/" + HA_STATE_FILE
}

///|
/// Read a directory's HA role marker. Returns (role, switched_at, from).
fn load_ha_state(dir : String) -> (String?, Int64, String?) {
  let path = ha_state_path(dir)
  let mut role : String? = None
  let mut at : Int64 = 0
  let mut from : String? = None
  if !@backend_native.file_exists(path) {
    return (role, at, from)
  }
  let data = @backend_native.read_file(path)
  let (lines, _) = split_complete_lines(data, true)
  for line in lines {
    for pair in @core.parse_kv_pairs(line) {
      if pair.0 == b"role" {
        role = Some(@utf8.decode_lossy(pair.1))
      } else if pair.0 == b"switched_at" {
        at = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
          _ => (0 : Int64)
        }
      } else if pair.0 == b"switched_from" {
        from = Some(@utf8.decode_lossy(pair.1))
      }
    }
  }
  (role, at, from)
}

///|
fn save_ha_state(
  dir : String,
  role : String,
  from : String,
) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  @backend_native.write_file(
    ha_state_path(dir),
    @utf8.encode(
      "role=" +
      role +
      "\nswitched_at=" +
      now_ms().to_string() +
      "\nswitched_from=" +
      from +
      "\n",
    ),
  )
}

///|
/// Liveness probe stronger than `file_exists`: a directory that disappeared is
/// down, and a directory whose MANIFEST exists but cannot be decoded (torn or
/// corrupt) or whose newest segment file is missing is not a usable node
/// either. Guards failover away from a mounted-but-broken primary and refuses
/// to promote a broken replica.
fn ha_probe(dir : String) -> Bool {
  if !@backend_native.file_exists(dir) {
    return false
  }
  let mpath = dir + "/" + @backend_native.MANIFEST_NAME
  if !@backend_native.file_exists(mpath) {
    return true
  }
  let decoded : @log.Manifest? = Some(
    @log.decode_manifest(@backend_native.read_file(mpath)),
  ) catch {
    _ => None
  }
  match decoded {
    None => false
    Some(m) =>
      if m.segment_bases.length() == 0 {
        true
      } else {
        let last = m.segment_bases[m.segment_bases.length() - 1]
        @backend_native.file_exists(
          dir + "/" + @segment.segment_file_name(last),
        )
      }
  }
}

///|
/// FNV-1a 64 over one record's identity (offset/timestamp/kind/key/value).
/// Prefix digests let replication compare overlapping history without
/// materializing records: equal digests mean the common prefix is identical.
const HA_FNV_BASE : UInt64 = 14695981039346656037

///|
const HA_FNV_PRIME : UInt64 = 1099511628211

///|
fn ha_mix(h : UInt64, v : UInt64) -> UInt64 {
  (h ^ v) * HA_FNV_PRIME
}

///|
fn ha_prefix_digest(dir : String, upto : UInt64) -> UInt64 raise @io.IoError {
  run_locked(dir, false, () => {
    let log = open_log_sync(dir, (0 : Int64), @log.SyncPolicy::Never)
    let mut h = HA_FNV_BASE
    log.for_each((0 : UInt64), upto, rec => {
      h = ha_mix(h, rec.offset)
      h = ha_mix(h, rec.timestamp.reinterpret_as_uint64())
      h = ha_mix(h, if rec.is_delete() { (1 : UInt64) } else { (0 : UInt64) })
      h = ha_mix(h, @core.fnv1a_hash(rec.key).to_uint64())
      h = ha_mix(h, rec.value.length().to_uint64())
      h = ha_mix(h, @core.fnv1a_hash(rec.value).to_uint64())
    })
    close_log(log)
    h
  })
}

///|
/// Whether two directories differ inside their common offset prefix. `None`
/// means either side is unreachable (the caller cannot judge). Offsets alone
/// cannot tell: an old primary and a promoted replica can both hold three
/// records while offset 2 differs (c vs d), which is exactly the split-brain
/// shape a forward sync must not silently overwrite.
fn ha_prefix_diverged(a : String, b : String) -> Bool? {
  let oa = run_locked_snapshot_offset(a)
  let ob = run_locked_snapshot_offset(b)
  if oa < 0 || ob < 0 {
    return None
  }
  let common = if oa < ob { oa } else { ob }
  if common <= 0 {
    return Some(false)
  }
  let ha = ha_prefix_digest(a, common.to_uint64()) catch { _ => return None }
  let hb = ha_prefix_digest(b, common.to_uint64()) catch { _ => return None }
  Some(ha != hb)
}

///|
fn replicate_pass(
  src : String,
  dst : String,
  allow_trim~ : Bool = false,
  verify_content~ : Bool = true,
) -> Int32 raise @io.IoError {
  if !@backend_native.file_exists(src) || !ha_probe(src) {
    raise @io.IoError::Invalid("source unavailable or unreadable: " + src)
  }
  // HA safety (3.5): a target promoted by ha-failover must never be trimmed by
  // a stale forward sync after the old primary returns — that would delete
  // writes made on the replica during the outage. Require an explicit
  // ha-rebalance / ha-failover role change instead.
  let (dst_role, _, _) = load_ha_state(dst)
  match dst_role {
    Some(r) =>
      if r == "primary" {
        raise @io.IoError::Invalid(
          "replicate target " +
          dst +
          " is promoted to primary; run ha-rebalance or ha-failover",
        )
      }
    None => ()
  }
  // HA safety (3.5 fourth round): the role marker above only exists after a
  // ha-failover, but the plain `replicate` replica — the M123 path where the
  // client just switches directories — carries none, and its outage writes
  // were trimmed silently by the very next forward sync (measured: replica
  // 55 -> 50, no warning). Guard on the data itself: when the target holds
  // more records than the source, the source cannot supply them and the
  // mirror would delete them. Only ha-rebalance (whose contract is "the new
  // primary wins", with the discard reported) passes allow_trim.
  let src_off = run_locked_snapshot_offset(src)
  let dst_off = run_locked_snapshot_offset(dst)
  if !allow_trim && src_off >= 0 && dst_off > src_off {
    raise @io.IoError::Invalid(
      "replicate target " +
      dst +
      " holds " +
      (dst_off - src_off).to_string() +
      " record(s) the source lacks (offset " +
      dst_off.to_string() +
      " vs " +
      src_off.to_string() +
      "); a forward sync would delete them (writes made on the replica during " +
      "an outage?) — promote it with ha-failover, rebalance from it, or pass " +
      "--allow-trim to confirm the source wins",
    )
  }
  // 3.5 fifth round: equal offsets do not prove equal history (c vs d at the
  // same offset after an outage switch). Compare the common prefix before the
  // mirror overwrites it. One-shot syncs and the first pass after a failed
  // follow check this; steady-state follow polls skip the O(n) scan.
  if !allow_trim && verify_content && src_off >= 0 && dst_off >= 0 {
    let common = if src_off < dst_off { src_off } else { dst_off }
    if common > 0 {
      let diverged = match ha_prefix_diverged(src, dst) {
        Some(d) => d
        None => false
      }
      if diverged {
        raise @io.IoError::Invalid(
          "replicate source " +
          src +
          " and target " +
          dst +
          " diverge inside their common " +
          common.to_string() +
          " record(s): the same offsets carry different content (writes made " +
          "on both sides during an outage?). A forward sync would overwrite " +
          "them — run ha-failover/ha-rebalance, or pass --allow-trim to " +
          "confirm the source wins",
        )
      }
    }
  }
  run_locked(src, true, () => {
    let log = open_log(src)
    log.flush()
    @backend_native.flush_meta(src, log)
    close_log(log)
    @backend_native.backup_log_dir(src, dst)
  })
}

///|
/// Continuous replica sync (3.5): one pass flushes the source's data and
/// metadata, then incrementally mirrors every changed segment, sidecar and
/// manifest into `dst` — the same engine as `backup`, so `dst` is always a
/// complete, fully usable log with preserved offsets and cursors. With
/// `--follow` the pass repeats on an interval (default 200ms,
/// `MOONLOG_REPLICATE_INTERVAL`); an unreachable, locked or corrupt source
/// only logs a WARN and retries, leaving the replica readable and writable
/// while the primary is down. Failover is directory-level: point reads and
/// writes at the replica (single-writer by convention — no automatic
/// arbitration), and rebalance by running `replicate` back from the promoted
/// replica once the old primary returns.

///|
/// Promote `replica` to primary after the primary becomes unreachable (3.5
/// automatic failover = this command driven by `ha-watch` or a supervisor).
/// The replica is marked `role=primary`; a reachable old primary is marked
/// `role=standby`, and a later stale `replicate old new` is refused by
/// replicate_pass so replica writes are never trimmed. `--active <link>`
/// atomically repoints the link at the replica, giving clients one stable
/// path across failover.
fn cmd_ha_failover(
  primary : String,
  replica : String,
  active : String?,
  other_replicas : Array[String],
  json : Bool,
  force : Bool,
) -> Unit raise @io.IoError {
  if !@backend_native.file_exists(replica) || !ha_probe(replica) {
    raise @io.IoError::Invalid("replica unavailable or unreadable: " + replica)
  }
  let (r_role, _, _) = load_ha_state(replica)
  if !force && r_role is Some(r) && r == "primary" {
    raise @io.IoError::Invalid(
      "refusing to fail over: " + replica + " is already primary",
    )
  }
  let primary_present = @backend_native.file_exists(primary)
  let primary_reachable = ha_probe(primary)
  if !force && primary_reachable {
    raise @io.IoError::Invalid(
      "refusing to fail over: primary still reachable (" +
      primary +
      "); failover is for node-down scenarios (--force overrides)",
    )
  }
  save_ha_state(replica, "primary", primary)
  if primary_present {
    if primary_reachable {
      save_ha_state(primary, "standby", replica)
    } else {
      // The directory is mounted but unusable (torn MANIFEST/missing active
      // segment). Best effort: a read-only mount must not abort a failover
      // that just decided this node is unhealthy.
      ignore(save_ha_state(primary, "standby", replica) catch { _ => () })
    }
  }
  // RPO visibility at the switch (3.5 fourth round): the promotion is the
  // moment the divergence window becomes permanent until a rebalance, so the
  // lag is reported right here. The value is the records the switch would
  // lose: how far the replica trails the old primary, floored at 0 (a
  // replica that already leads the primary loses nothing). When the old
  // primary is down the lag cannot be measured (its offset is unknown) —
  // the value stays -1 and the report says so, rather than implying a clean
  // switch.
  let lag : Int64 = if primary_reachable {
    let po = run_locked_snapshot_offset(primary)
    let ro = run_locked_snapshot_offset(replica)
    if po < 0 || ro < 0 {
      (-1 : Int64)
    } else if po > ro {
      po - ro
    } else {
      (0 : Int64)
    }
  } else {
    (-1 : Int64)
  }
  let lag_json = if lag >= 0 { lag.to_string() } else { "null" }
  match active {
    Some(link) => @backend_native.replace_symlink(replica, link)
    None => ()
  }
  // Multi-replica topology (3.5 third round): mark the remaining replicas
  // standby and report how far each trails the new primary, so none is left
  // an orphan with an unknown role after the switch.
  let others : Array[String] = []
  for other in other_replicas {
    if other == replica {
      continue
    }
    if !ha_probe(other) {
      others.push("\"" + json_escape_str(other) + "\":\"unreachable\"")
      continue
    }
    ignore(save_ha_state(other, "standby", replica) catch { _ => () })
    let lag = ha_lag(replica, other)
    others.push(
      "\"" + json_escape_str(other) + "\":{\"lag\":" + lag.to_string() + "}",
    )
  }
  if json {
    println(
      "{\"failover\":true,\"primary\":\"" +
      json_escape_str(replica) +
      "\",\"from\":\"" +
      json_escape_str(primary) +
      "\",\"primary_reachable\":" +
      (if primary_reachable { "true" } else { "false" }) +
      ",\"forced\":" +
      (if force { "true" } else { "false" }) +
      ",\"lag\":" +
      lag_json +
      ",\"active\":" +
      (match active {
        Some(l) => "\"" + json_escape_str(l) + "\""
        None => "null"
      }) +
      (if others.length() > 0 {
        let joined = StringBuilder()
        for o in others {
          joined.write_string(o)
          joined.write_string(",")
        }
        let body = joined.to_string()
        ",\"other_replicas\":{" +
        body.substring(start=0, end=body.length() - 1) +
        "}"
      } else {
        ""
      }) +
      "}",
    )
  } else {
    println("promoted " + replica + " to primary (from " + primary + ")")
    if lag >= 0 {
      println(
        "lag " +
        lag.to_string() +
        " record(s) behind the old primary at the switch",
      )
    } else {
      println(
        "old primary unreachable — its lag at the switch is unknown; writes " +
        "it held after the last sync (if any) return via ha-rebalance",
      )
    }
    match active {
      Some(l) => println("active path now points at " + replica + " via " + l)
      None => ()
    }
    if !primary_reachable {
      println("old primary unreachable — not marked standby")
    }
    for o in others {
      println("other-replica " + o)
    }
  }
}

///|
/// Offsets the second directory trails (+) the first by; -1 when either side
/// cannot be opened (unreachable). Read under a shared lock so the
/// comparison is not torn by a concurrent writer. Powers the lag report on
/// `ha-failover --other-replicas` and `ha-status`.
fn ha_lag(ahead : String, behind : String) -> Int64 {
  let pa = run_locked_snapshot_offset(ahead)
  let pb = run_locked_snapshot_offset(behind)
  if pa < 0 || pb < 0 {
    return (-1 : Int64)
  }
  pa - pb
}

///|
/// Next offset of a directory under a shared lock; -1 when it does not exist
/// or cannot be opened (never creates the directory).
fn run_locked_snapshot_offset(dir : String) -> Int64 {
  if !@backend_native.file_exists(dir) {
    return (-1 : Int64)
  }
  run_locked(dir, false, () => {
    let log = open_log_sync(dir, (0 : Int64), @log.SyncPolicy::Never)
    let n = log.next_offset().reinterpret_as_int64()
    close_log(log)
    n
  }) catch {
    _ => (-1 : Int64)
  }
}

///|
/// Node status (3.5 third round): `replica` is optional — probing a single
/// directory (or a crashed node by path) no longer needs a made-up second
/// argument — and when both sides are reachable the report includes
/// `lag`: how many offsets the replica trails the primary, the number a
/// failover is allowed to lose (the async replication window).
fn cmd_ha_status(primary : String, replica : String?, json : Bool) -> Unit {
  let p_exists = @backend_native.file_exists(primary)
  let p_readable = ha_probe(primary)
  let (p_role, p_at, p_from) = load_ha_state(primary)
  let pname = match p_role {
    Some(r) => r
    None =>
      if p_readable {
        "primary"
      } else if p_exists {
        "unreachable"
      } else {
        "down"
      }
  }
  let r_exists = match replica {
    Some(r) => @backend_native.file_exists(r)
    None => false
  }
  let r_readable = match replica {
    Some(r) => ha_probe(r)
    None => false
  }
  let (r_role, r_at, r_from) = match replica {
    Some(r) => load_ha_state(r)
    None => (None, (0 : Int64), None)
  }
  let rname = match r_role {
    Some(r) => r
    None =>
      if r_readable {
        "replica"
      } else if r_exists {
        "unreachable"
      } else {
        "down"
      }
  }
  let lag = match replica {
    Some(r) =>
      if p_readable && r_readable {
        ha_lag(primary, r)
      } else {
        (-1 : Int64)
      }
    None => (-1 : Int64)
  }
  let lag_json = if lag >= 0 { lag.to_string() } else { "null" }
  if json {
    println(
      "{\"primary\":{\"path\":\"" +
      json_escape_str(primary) +
      "\",\"exists\":" +
      (if p_exists { "true" } else { "false" }) +
      ",\"readable\":" +
      (if p_readable { "true" } else { "false" }) +
      ",\"role\":\"" +
      json_escape_str(pname) +
      "\",\"switched_at\":" +
      p_at.to_string() +
      ",\"switched_from\":" +
      (match p_from {
        Some(f) => "\"" + json_escape_str(f) + "\""
        None => "null"
      }) +
      "}" +
      (match replica {
        Some(r) =>
          ",\"replica\":{\"path\":\"" +
          json_escape_str(r) +
          "\",\"exists\":" +
          (if r_exists { "true" } else { "false" }) +
          ",\"readable\":" +
          (if r_readable { "true" } else { "false" }) +
          ",\"role\":\"" +
          json_escape_str(rname) +
          "\",\"switched_at\":" +
          r_at.to_string() +
          ",\"switched_from\":" +
          (match r_from {
            Some(f) => "\"" + json_escape_str(f) + "\""
            None => "null"
          }) +
          ",\"lag\":" +
          lag_json +
          "}"
        None => ""
      }) +
      "}",
    )
  } else {
    println(
      "primary " +
      primary +
      " role=" +
      pname +
      " exists=" +
      (if p_exists { "yes" } else { "no" }) +
      " readable=" +
      (if p_readable { "yes" } else { "no" }),
    )
    match replica {
      Some(r) => {
        println(
          "replica " +
          r +
          " role=" +
          rname +
          " exists=" +
          (if r_exists { "yes" } else { "no" }) +
          " readable=" +
          (if r_readable { "yes" } else { "no" }),
        )
        if lag >= 0 {
          println("lag " + lag.to_string() + " record(s) behind the primary")
        } else {
          println("lag unknown (both sides must be readable)")
        }
      }
      None => ()
    }
  }
}

///|
/// Rebalance after failover: mirror the promoted primary back onto the old
/// primary directory (single-writer: the new primary wins), then mark the old
/// directory as a standby so a later forward sync is still refused. Writes
/// that diverged on the old directory while it was down (and never made it to
/// the promoted primary) are discarded by the switch — M123's "the new
/// primary wins" contract — but they are counted and reported instead of
/// vanishing silently.
fn cmd_ha_rebalance(
  old_primary : String,
  new_primary : String,
  json : Bool,
) -> Unit raise @io.IoError {
  if !@backend_native.file_exists(new_primary) || !ha_probe(new_primary) {
    raise @io.IoError::Invalid(
      "new primary unavailable or unreadable: " + new_primary,
    )
  }
  // Mark the old directory as a standby first so replicate_pass accepts it as
  // a target even if it carried a stale primary marker.
  save_ha_state(old_primary, "standby", new_primary)
  let old_off = run_locked_snapshot_offset(old_primary)
  let new_off = run_locked_snapshot_offset(new_primary)
  // Equal offsets are not equal history: the old primary and the promoted
  // replica can both hold 3 records while offset 2 is c vs d. Report that
  // overlap divergence before the mirror overwrites it (3.5 fifth round).
  let content_diverged = if old_off >= 0 && new_off >= 0 {
    match ha_prefix_diverged(old_primary, new_primary) {
      Some(d) => d
      None => false
    }
  } else {
    false
  }
  let n = replicate_pass(new_primary, old_primary, allow_trim=true)
  let discarded : Int64 = if old_off >= 0 && new_off >= 0 && old_off > new_off {
    old_off - new_off
  } else {
    0
  }
  if json {
    println(
      "{\"rebalanced\":true,\"target\":\"" +
      json_escape_str(old_primary) +
      "\",\"from\":\"" +
      json_escape_str(new_primary) +
      "\",\"segments\":" +
      n.to_string() +
      ",\"discarded\":" +
      discarded.to_string() +
      ",\"content_diverged\":" +
      (if content_diverged { "true" } else { "false" }) +
      "}",
    )
  } else {
    println(
      "rebalanced " +
      old_primary +
      " from " +
      new_primary +
      " (" +
      n.to_string() +
      " segment(s))",
    )
    if discarded > 0 {
      println(
        "discarded " +
        discarded.to_string() +
        " record(s) that existed only on the old directory (diverged while " +
        "it was down; the new primary wins)",
      )
    }
    if content_diverged {
      println(
        "overlapping records differed; the new primary overwrote the old " +
        "directory's version at the same offsets",
      )
    }
    println("old primary is now a standby; new primary remains authoritative")
  }
}

///|
/// Watch the primary and promote the replica when the node has been
/// unreachable (or unreadable) for `fail_threshold` consecutive probes.
/// Rebalance-on-return is enabled by default: the watcher then keeps
/// supervising the old primary's return and runs `ha-rebalance` once it has
/// been healthy for the same threshold, so recovery is automatic after a node
/// outage. A watcher restarted after a completed promotion joins the return
/// phase instead of trying to promote an already-primary replica again.
/// `--no-rebalance` keeps the old contract: exit right after promotion for a
/// supervisor to restart.
fn cmd_ha_watch(
  primary : String,
  replica : String,
  active : String,
  interval : Int32,
  fail_threshold : Int32,
  json : Bool,
  once : Bool,
  rebalance_on_return : Bool,
) -> Unit raise @io.IoError {
  // A threshold below 1 fires on the very first probe regardless of the
  // primary's health (0 >= 0 is always true) — a configuration error, not a
  // policy; an interval below 1 spins the probe loop with no delay.
  if fail_threshold < 1 {
    raise @io.IoError::Invalid("fail-threshold must be >= 1")
  }
  if interval < 1 {
    raise @io.IoError::Invalid("interval must be >= 1")
  }
  let (r_role, _, _) = load_ha_state(replica)
  let mut promoted = match r_role {
    Some(r) => r == "primary"
    None => false
  }
  if promoted {
    // A restarted watcher finds the promotion already durable, but the active
    // link may still point at the dead node if the first process died between
    // saving the role and replacing the symlink.
    @backend_native.replace_symlink(replica, active)
  } else {
    let mut fails : Int32 = 0
    while true {
      if ha_probe(primary) {
        fails = 0
      } else {
        fails = fails + 1
      }
      if fails >= fail_threshold {
        // The failover raises when the guardrails reject it (primary came
        // back mid-watch, or another watcher already promoted the replica) —
        // surfacing the refusal beats lying about a completed switch.
        cmd_ha_failover(primary, replica, Some(active), [], json, false)
        if json {
          println(
            "{\"watch\":true,\"primary\":\"" +
            json_escape_str(primary) +
            "\",\"promoted\":\"" +
            json_escape_str(replica) +
            "\",\"failover_complete\":true}",
          )
        } else {
          println("ha-watch: primary unreachable, failover complete")
        }
        promoted = true
        break
      }
      if once {
        return
      }
      @backend_native.sleep_ms(interval)
    }
  }
  if once || !rebalance_on_return {
    return
  }
  // Return phase (3.5 fifth round): the old node is back when it has probed
  // healthy for the same threshold; rebalance makes it a standby of the new
  // primary. Reads/writes keep using the active link, which already points at
  // the new primary.
  let mut healthy : Int32 = 0
  while true {
    if ha_probe(primary) {
      healthy = healthy + 1
    } else {
      healthy = 0
    }
    if healthy >= fail_threshold {
      cmd_ha_rebalance(primary, replica, json)
      if json {
        println(
          "{\"watch\":true,\"primary\":\"" +
          json_escape_str(primary) +
          "\",\"rebalanced_from\":\"" +
          json_escape_str(replica) +
          "\",\"rebalance_complete\":true}",
        )
      } else {
        println("ha-watch: old primary returned, rebalance complete")
      }
      return
    }
    @backend_native.sleep_ms(interval)
  }
}

///|
fn cmd_replicate(
  src : String,
  dst : String,
  follow : Bool,
  allow_trim : Bool,
) -> Unit raise @io.IoError {
  if follow {
    let mut was_ok = true
    // First pass and the first pass after a failed one verify the common
    // prefix (3.5 fifth round). Steady-state polls skip the O(n) digest; an
    // outage switch is always preceded by failed passes, so the resync still
    // catches equal-offset divergence.
    let mut verify_content = true
    while true {
      let n = replicate_pass(src, dst, allow_trim~, verify_content~) catch {
        _ => -1
      }
      if n < 0 {
        if was_ok {
          println(
            "WARN replicate: source unavailable or sync refused, retrying",
          )
          was_ok = false
        }
        verify_content = true
      } else {
        if n > 0 || !was_ok {
          println("synced " + n.to_string() + " segment(s) to " + dst)
        }
        was_ok = true
        verify_content = false
      }
      @backend_native.sleep_ms(replicate_interval_ms())
    }
  } else {
    let n = replicate_pass(src, dst, allow_trim~)
    println("synced " + n.to_string() + " segment(s) to " + dst)
  }
}

///|
/// Poll interval for `follow`, overridable with `MOONLOG_FOLLOW_INTERVAL`.
fn follow_interval_ms() -> Int32 raise @io.IoError {
  match @env.get_env_var("MOONLOG_FOLLOW_INTERVAL") {
    Some(v) => {
      let w : Int32 = @string.parse_int(v) catch { _ => 200 }
      if w >= 1 {
        w
      } else {
        // Zero or negative turns the follow loop into a busy poll: sleep_ms
        // with a non-positive delay returns immediately, so the 200ms-idle
        // tail becomes a while-true scan burning a full core on a directory
        // that may never change — a production tail must fail loudly, not
        // cook the node silently (4.5 fourth round).
        raise @io.IoError::Invalid(
          "follow interval must be >= 1ms: " +
          w.to_string() +
          " (check MOONLOG_FOLLOW_INTERVAL)",
        )
      }
    }
    None => 200
  }
}

///|
/// ASCII-lowercase a level value so live filtering accepts the uppercase
/// spellings common in structured logs (`ERROR`, `Warn`) and stays
/// consistent with the case-insensitive schema comparisons.
fn follow_lower_ascii(s : Bytes) -> Bytes {
  let buf = @buffer.Buffer::Buffer()
  let mut i = 0
  while i < s.length() {
    let c = s.at(i).to_int()
    buf.write_byte((if c >= 65 && c <= 90 { c + 32 } else { c }).to_byte())
    i = i + 1
  }
  buf.to_bytes()
}

///|
/// Tail the log: print new records as they are appended, polling the
/// directory until interrupted. `start` selects the first offset to print
/// (`-` resumes from the persisted cursor, `tail` starts at the current end,
/// default 0); with `--name <cursor>` the persisted cursor is the named one.
/// With `--commit`, each batch advances that cursor so later runs resume
/// past it; run only one committing follower per cursor at a time. With
/// `--json`, records print as single-line JSON objects (UTF-8 text assumed)
/// instead of the plain form. With `--once`, a single pass is made and the
/// command returns (for scripts and tests). Live-debug filters (4.5) narrow
/// what is printed without changing the cursor: `--match <text>` keeps
/// records whose key or value contains the substring, `--level-min <level>`
/// keeps records with at least that severity rank (unknown levels are
/// excluded, same as query), `--service <svc>` keeps records whose key or
/// unified-schema service field matches (case-insensitive). Both field
/// filters understand JSON values (flattened like 2.1) as well as `k=v`
/// text, so SDK-appended structured logs tail correctly. The closing summary
/// reports fetched/filtered counts and the maximum observed live lag, and is
/// printed even when the tail is stopped by SIGTERM/SIGINT.
/// End-to-end latency is bounded by the poll interval (default 200ms,
/// `MOONLOG_FOLLOW_INTERVAL`); while records keep arriving the follower
/// re-polls immediately (1ms yield) instead of sleeping out the interval.
/// Output is flushed once per poll batch by default: the C runtime buffers
/// stdout when it is a pipe or file, so without a flush a low-traffic tail
/// could sit in the 4KB block buffer for seconds even though the record was
/// already fetched — the end-to-end latency SLA would hold on a terminal but
/// silently break in every production pipeline. `--flush` additionally
/// flushes after every record (tail -f of a single trickling stream),
/// `--no-flush` opts back into full buffering for throughput-only consumers.
fn cmd_follow(
  dir : String,
  start : String,
  once : Bool,
  commit : Bool,
  json : Bool,
  name : String?,
  match_text : String?,
  level_min : String?,
  service : String?,
  flush : Bool,
  no_flush : Bool,
) -> Unit raise @io.IoError {
  // 6.2 tenant concurrency quota: a resident follower holds a process and a
  // poll loop for as long as it runs, so it must count against the role's
  // query-concurrent slots like any other query entry point.
  acquire_tenant_query_quota(dir)
  let scope = active_scope(dir)
  let mut from : UInt64 = (0 : UInt64)
  if start == "tail" {
    let lock = @backend_native.DirLock::acquire_timeout(
      dir,
      false,
      lock_timeout_ms(),
    )
    let log = open_log(dir) catch {
      e => {
        lock.release()
        raise e
      }
    }
    from = log.next_offset()
    close_log(log)
    lock.release()
  } else if start == "-" {
    from = match name {
      Some(n) => @backend_native.load_named_cursor(dir, n)
      None => @backend_native.load_cursor(dir)
    }
  } else {
    from = parse_offset(start)
  }
  // 4.5 live-debug filters: they narrow the printed stream only — skipped
  // records are consumed too, so `--commit` cursors keep advancing.
  let match_b : Bytes? = match match_text {
    Some(t) => Some(@utf8.encode(t))
    None => None
  }
  let service_b : Bytes? = match service {
    Some(sv) => Some(@utf8.encode(sv))
    None => None
  }
  let min_rank : Int32? = match level_min {
    Some(l) => {
      let r = @core.level_rank(@utf8.encode(l))
      if r < 0 {
        raise @io.IoError::Invalid("invalid level: " + l)
      }
      Some(r)
    }
    None => None
  }
  let interval = follow_interval_ms()
  // A long-running tail exits cooperatively on SIGTERM/SIGINT so the closing
  // summary survives the signal (production live tail).
  @backend_native.install_shutdown_handler()
  let mut fetched = 0
  let mut filtered = 0
  let mut max_lag : Int64 = -1
  let mut go = true
  while go && !@backend_native.shutdown_requested() {
    // Snapshot round (4.6): hold the directory lock only while the segment
    // snapshot is opened — decoding, filtering and printing run lock-free, so
    // a burst of new records cannot stall ingestion while it is being tailed.
    let lock = @backend_native.DirLock::acquire_timeout(
      dir,
      false,
      lock_timeout_ms(),
    )
    // A corrupt MANIFEST or a vanished segment raises here; release the
    // directory lock on that path too, or one bad poll wedges every later
    // writer behind a leaked flock (same failure run_locked already guards).
    let log = open_log(dir) catch {
      e => {
        lock.release()
        raise e
      }
    }
    let next = log.next_offset()
    lock.release()
    let had_new = next > from
    if had_new {
      let recs = log.scan_range(from, next)
      // One clock read per batch: live lag compares the event timestamp of
      // each record with the time the follower observed it.
      let observed_at = now_ms()
      for rec in recs {
        let mut keep = true
        match match_b {
          Some(nb) =>
            if !match_needle(rec.key, nb, false) &&
              !match_needle(rec.value, nb, false) {
              keep = false
            }
          None => ()
        }
        if keep {
          // Structured values (JSON lines / nested JSON from 2.1, flat or
          // dotted) are flattened so live filters read the same unified
          // schema fields as query (2.2): `--level-min` accepts level aliases
          // (severity/lvl/...) and `--service` matches the record key or the
          // service field, case-insensitively.
          let needs_fields = match service_b {
            Some(_) => true
            None =>
              match min_rank {
                Some(_) => true
                None => false
              }
          }
          if needs_fields {
            let sf = @core.schema_from_fields(
              ctx_value_fields(rec.value),
              (0 : Int64),
            )
            match service_b {
              Some(sb) => {
                let mut sm = ctx_bytes_eq_ci(rec.key, sb)
                if !sm {
                  sm = match sf.service {
                    Some(sv) => ctx_bytes_eq_ci(sv, sb)
                    None => false
                  }
                }
                if !sm {
                  keep = false
                }
              }
              None => ()
            }
            if keep {
              match min_rank {
                Some(r) => {
                  let lr = match sf.level {
                    Some(l) => @core.level_rank(follow_lower_ascii(l))
                    None => -1
                  }
                  // A level filter requires a known level (same as query).
                  if lr < 0 || lr < r {
                    keep = false
                  }
                }
                None => ()
              }
            }
          }
        }
        if keep && !scope_allows_key(scope, rec.key) {
          keep = false
        }
        if keep {
          if json {
            print_json_record(rec)
          } else {
            print_record(rec)
          }
          if flush {
            @backend_native.flush_stdout()
          }
          let lag = observed_at - rec.timestamp
          if lag >= 0 && lag > max_lag {
            max_lag = lag
          }
          fetched = fetched + 1
        } else {
          filtered = filtered + 1
        }
      }
      from = next
      if commit {
        match name {
          Some(n) => @backend_native.save_named_cursor(dir, n, from)
          None => @backend_native.save_cursor(dir, from)
        }
      }
      // Batch flush (4.5): only `--flush` used to push records out, so a
      // piped/file stdout kept them in the C block buffer until it filled —
      // a quiet production stream looked stalled for seconds. One flush per
      // poll batch keeps the observed latency at the poll interval while
      // staying far cheaper than a per-record flush.
      if flush || !no_flush {
        @backend_native.flush_stdout()
      }
    }
    close_log(log)
    if once {
      go = false
    } else if had_new {
      // Records were available: poll again immediately (a 1ms yield keeps a
      // fast writer from starving the follower) instead of waiting out the
      // full interval. Idle rounds keep the configurable interval.
      @backend_native.sleep_ms(1)
    } else {
      @backend_native.sleep_ms(interval)
    }
  }
  let lag_text = if max_lag >= 0 { max_lag.to_string() + "ms" } else { "n/a" }
  let summary = "(" +
    fetched.to_string() +
    " records, cursor " +
    from.to_string() +
    "; " +
    filtered.to_string() +
    " filtered, max lag " +
    lag_text +
    ")"
  if json {
    // 4.3 output purity: the closing summary is a status line, not a record —
    // in --json mode it must not corrupt the JSONL stream on stdout.
    eprintln(summary)
  } else {
    println(summary)
  }
  if flush || !no_flush {
    @backend_native.flush_stdout()
  }
}

///|
/// The file-name part of a path (after the last '/'), used to key the ingest
/// position cursor per source file.
fn path_basename(path : String) -> String {
  let mut last = -1
  let mut i = 0
  while i < path.length() {
    if path[i].to_int() == 47 {
      last = i
    }
    i = i + 1
  }
  if last < 0 {
    path
  } else {
    path[last + 1:path.length()].to_owned()
  }
}

///|
/// Split `data` into lines (ending at '\n', with a preceding '\r' stripped,
/// empty lines skipped). Returns the lines and how many bytes they occupy.
/// With `include_tail`, a trailing fragment without a newline is also a line
/// and counts as consumed; without it the fragment is left for the next read
/// so a poller never ingests a half-written line.

///|
/// Percent-encode a string into a filesystem-safe cursor component:
/// `[A-Za-z0-9._-]` pass through, everything else becomes `%XX` — so cursor
/// names derived from source paths stay unambiguous and single-component.
fn encode_cursor_component(s : String) -> String {
  let bytes = @utf8.encode(s)
  let sb = StringBuilder()
  let mut i = 0
  while i < bytes.length() {
    let c = bytes[i].to_int()
    let safe = (c >= 97 && c <= 122) ||
      (c >= 65 && c <= 90) ||
      (c >= 48 && c <= 57) ||
      c == 46 ||
      c == 45 ||
      c == 95
    if safe {
      sb.write_string(@utf8.decode_lossy(@core.slice(bytes, i, i + 1)))
    } else {
      let hex = [
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E",
        "F",
      ]
      sb.write_string("%" + hex[(c >> 4) & 15] + hex[c & 15])
    }
    i = i + 1
  }
  sb.to_string()
}

///|
/// Agent ingest cursor name (1.1): default is the percent-encoded source
/// path, so same-named files in different directories no longer share one
/// breakpoint; `--cursor-name` overrides it explicitly.
fn ingest_cursor_name(file : String, explicit : String?) -> String {
  match explicit {
    Some(n) => "ingest-" + encode_cursor_component(n)
    None => "ingest-" + encode_cursor_component(file)
  }
}

///|
fn split_complete_lines(
  data : Bytes,
  include_tail : Bool,
) -> (Array[Bytes], Int64) {
  let out : Array[Bytes] = []
  let mut start = 0
  let mut consumed = 0
  let mut i = 0
  while i < data.length() {
    if data.at(i).to_int() == 10 {
      let mut end = i
      if end > start && data.at(end - 1).to_int() == 13 {
        end = end - 1
      }
      if end > start {
        out.push(@core.slice(data, start, end))
      }
      consumed = i + 1
      start = i + 1
    }
    i = i + 1
  }
  if include_tail && start < data.length() {
    let mut end = data.length()
    if end > start && data.at(end - 1).to_int() == 13 {
      end = end - 1
    }
    if end > start {
      out.push(@core.slice(data, start, end))
    }
    consumed = data.length()
  }
  (out, consumed.to_int64())
}

///|
/// Number of source bytes kept as the rotation signature: enough that a
/// rotated file is very unlikely to repeat the same tail by chance, small
/// enough that saving it with every cursor update stays negligible.
const INGEST_TAIL_LEN : Int32 = 64

///|
/// Read the last `INGEST_TAIL_LEN` bytes before `pos` — the signature of what
/// this ingest pipeline has already consumed. Empty when the position is zero
/// or the file cannot be read.
fn ingest_read_tail(file : String, pos : Int64) -> Bytes {
  if pos <= (0 : Int64) {
    return b""
  }
  let want = if pos < INGEST_TAIL_LEN.to_int64() {
    pos.to_int()
  } else {
    INGEST_TAIL_LEN
  }
  let f = @backend_native.NativeFileLog::open_readonly(file) catch {
    _ => return b""
  }
  let data = f.read_at(pos - want.to_int64(), want) catch { _ => b"" }
  f.close()
  data
}

///|
/// Whether the bytes ending at the committed position are still the ones that
/// were consumed. False means the source was rotated or rewritten under the
/// position (even when the new file is larger), so ingest must restart at 0.
fn ingest_tail_matches(file : String, pos : Int64, tail : Bytes) -> Bool {
  let current = ingest_read_tail(file, pos)
  current.length() == tail.length() && current == tail
}

///|
/// Parse one raw line into `name=value` field pairs according to the format:
/// - `kv`: space-separated `name=value` pairs (as-is).
/// - `json`: top-level JSON object fields (numbers/booleans render as text;
///   malformed JSON yields no fields).
/// - `template`: `<name>` placeholders matched against `template`; lines that
///   do not match fall back to the whole line as the value.
/// - `lines`: no fields (the whole line is the value; key is the constant).
/// Returns `(key, value, fields)` where key/value are chosen per the options.

///|
/// Lines without kv fields still carry a timestamp in their leading tokens —
/// RFC 3164 (`Nov 25 10:00:00 node-1 sshd[123]: ...`), RFC 5424 / CRI
/// (`2026-11-25T10:00:00.123456789Z stdout F ...`). When a --schema ingest
/// finds no ts field among the kv pairs, growing prefixes of the first four
/// space-separated tokens go through the normalize chain anchored at now
/// (so the yearless RFC 3164 header can infer its year); the first prefix
/// that resolves to something other than the anchor becomes the ts field.
/// KV ts fields always win.
fn push_line_head_ts(line : Bytes, pairs : Array[(Bytes, Bytes)]) -> Unit {
  for pair in pairs {
    if @core.canonical_field(pair.0) == 0 {
      return
    }
  }
  let len = line.length()
  let mut i : Int32 = 0
  while i < len && line.at(i).to_int() == 32 {
    i = i + 1
  }
  let bounds : Array[(Int32, Int32)] = []
  let mut count = 0
  while i < len && count < 4 {
    let start = i
    while i < len && line.at(i).to_int() != 32 {
      i = i + 1
    }
    bounds.push((start, i))
    count = count + 1
    while i < len && line.at(i).to_int() == 32 {
      i = i + 1
    }
  }
  if bounds.length() == 0 {
    return
  }
  let start0 = bounds[0].0
  let now = now_ms()
  let mut n = 1
  while n <= bounds.length() {
    let end = bounds[n - 1].1
    if end - start0 > 64 {
      break
    }
    let prefix = @core.slice(line, start0, end)
    if @core.normalize_ts(prefix, now) != now {
      pairs.push((b"ts", prefix))
      return
    }
    n = n + 1
  }
}

///|
fn parse_ingest_line(
  line : Bytes,
  opts : IngestOptions,
) -> (Bytes, Bytes, Array[(Bytes, Bytes)]) {
  if opts.format == "kv" {
    let pairs = @core.parse_kv_pairs(line)
    let mut k : Bytes = opts.key_bytes
    let v = @buffer.Buffer::Buffer()
    let mut first = true
    for pair in pairs {
      if pair.0 == opts.field_bytes {
        k = pair.1
      } else {
        if !first {
          v.write_bytes(b" ")
        }
        first = false
        v.write_bytes(pair.0)
        v.write_bytes(b"=")
        v.write_bytes(pair.1)
      }
    }
    return (k, v.to_bytes(), pairs)
  }
  if opts.format == "json" {
    let fields = @core.json_object_fields(line) catch { _ => [] }
    return finish_parsed_fields(fields, line, opts)
  }
  if opts.format == "template" {
    return match opts.template_bytes {
      Some(t) =>
        match @core.parse_by_template(line, t) {
          Some(fields) => finish_parsed_fields(fields, line, opts)
          None => (opts.key_bytes, line, [])
        }
      None => (opts.key_bytes, line, [])
    }
  }
  // lines: no structured parsing by default, but a --schema ingest still
  // resolves the six canonical fields from kv-shaped lines (journald
  // `__REALTIME_TIMESTAMP=... _HOSTNAME=... MESSAGE=...`), so plain-text
  // sources get the same normalization as JSON/kv formats.
  if opts.schema {
    let pairs = @core.parse_kv_pairs(line)
    push_line_head_ts(line, pairs)
    return (opts.key_bytes, line, pairs)
  }
  (opts.key_bytes, line, [])
}

///|
/// Common field extraction for the json/template formats: `--key-field`
/// promotes a field to the record key (fallback constant "log"), and
/// `--value-field` picks the value field when given (fallback: the original
/// raw line).
fn finish_parsed_fields(
  fields : Array[(Bytes, Bytes)],
  raw_line : Bytes,
  opts : IngestOptions,
) -> (Bytes, Bytes, Array[(Bytes, Bytes)]) {
  let mut k : Bytes = opts.key_bytes
  let mut v : Bytes = raw_line
  for pair in fields {
    if pair.0 == opts.field_bytes {
      k = pair.1
    } else if pair.0 == opts.value_field_bytes {
      v = pair.1
    }
  }
  (k, v, fields)
}

///|
/// Chunk size for streaming an offline batch import. Memory stays bounded by
/// this chunk plus the single unfinished line crossing its boundary, instead
/// of the whole file (a multi-GB export used to be read in one allocation).
const INGEST_CHUNK : Int64 = 4194304

///|
/// Read `[offset, current end)` of a file, or empty bytes when the file shrank
/// below `offset` or cannot be opened.
fn read_from(path : String, offset : Int64) -> Bytes {
  let size = @backend_native.file_size(path)
  if size <= offset {
    return b""
  }
  let f = @backend_native.NativeFileLog::open_readonly(path) catch {
    _ => return b""
  }
  let data = f.read_at(offset, (size - offset).to_int()) catch { _ => b"" }
  f.close()
  data
}

///|
/// Ingest a log file into the directory: parse each complete line as one
/// record and append it, flushing in batches. `--once` (default) reads up to
/// the current end and returns; `--follow` keeps polling for appended lines.
/// The consumed byte position is persisted as the named cursor
/// `ingest-<basename>` so later runs resume instead of replaying, unless
/// `--from <bytes>` overrides it. A truncated or rotated file (size dropping
/// below the position) restarts from zero, and a missing file is waited for
/// in follow mode.
fn cmd_ingest(
  dir : String,
  file : String,
  follow : Bool,
  fifo : Bool,
  opts : IngestOptions,
  interval : String?,
  cursor_name_opt : String?,
) -> Unit raise @io.IoError {
  let interval_ms = match interval {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid interval: " + s)
      }
    None => 200
  }
  if fifo {
    cmd_ingest_fifo(dir, file, opts)
    return
  }
  // Agent collection runs for the lifetime of a deployment: handle
  // SIGTERM/SIGINT cooperatively so a stop request flushes the final batch,
  // persists the cursor and prints the terminal summary instead of killing
  // the process by the default signal disposition (exit 143, no summary).
  @backend_native.install_shutdown_handler()
  if @backend_native.path_is_dir(file) {
    raise @io.IoError::Invalid("source is a directory: " + file)
  }
  let dedup = match opts.dedup_field_bytes {
    Some(_) => Some(load_dedup_state(dir))
    None => None
  }
  let cursor_name = ingest_cursor_name(file, cursor_name_opt)
  // M180: cursor names are path-encoded so same-named files in different
  // directories no longer share one breakpoint. Migrate a legacy
  // `ingest-<basename>` cursor once (unless --from overrides the position).
  if opts.from_bytes is None {
    let legacy = "ingest-" + path_basename(file)
    if cursor_name != legacy {
      let new_val = @backend_native.load_named_cursor(dir, cursor_name)
      let old_val = @backend_native.load_named_cursor(dir, legacy)
      if new_val == (0 : UInt64) && old_val != (0 : UInt64) {
        @backend_native.save_named_cursor(dir, cursor_name, old_val)
        ignore(@backend_native.remove_named_cursor(dir, legacy))
        println(
          "cursor migrated: CURSOR." + legacy + " -> CURSOR." + cursor_name,
        )
      }
    }
  }
  // A missing source in one-shot mode is an operator error, not "0 records":
  // the old silent success made a mistyped path indistinguishable from an
  // empty file. Follow mode instead waits for the file to appear.
  if !follow && @backend_native.file_size(file) < (0 : Int64) {
    raise @io.IoError::Invalid("source file not found: " + file)
  }
  // Rotation identity: `--from` starts a fresh explicit position on whatever
  // file is there now; otherwise the cursor's saved tail signature lets a
  // restart notice that the path was rotated while the agent was down.
  let mut last_identity : Int64 = @backend_native.file_identity(file)
  let mut missing_noted = false
  let mut pos : Int64 = (0 : Int64)
  let mut tail : Bytes = b""
  match opts.from_bytes {
    Some(b) => pos = b
    None => {
      let (saved, saved_tail) = @backend_native.load_named_cursor_tail(
        dir, cursor_name,
      )
      pos = saved.reinterpret_as_int64()
      tail = saved_tail
    }
  }
  let mut total = 0
  let mut duplicates = 0
  let mut sampled_out = 0
  // Lines dropped specifically by --sample-rate (subset of sampled_out).
  let mut sampled_rate = 0
  let mut ts_fallback = 0
  let mut go = true
  while go && !@backend_native.shutdown_requested() {
    let size = @backend_native.file_size(file)
    if size < (0 : Int64) && follow && !missing_noted {
      println("waiting for source file: " + file)
      missing_noted = true
    }
    if size >= (0 : Int64) {
      missing_noted = false
      // Two independent rotation signals. Size alone is not enough: a rotated
      // file whose new content is already larger than the committed position
      // looks like a plain append, so the old code resumed at the old offset
      // and silently skipped the new file's head. The inode/device identity
      // catches it on ordinary filesystems, but overlayfs reuses the inode
      // when a file is removed and recreated immediately, so the committed
      // position is also verified against the signature of the bytes consumed
      // at that position (saved with the cursor, so it survives a restart).
      let identity = @backend_native.file_identity(file)
      let rotated_by_identity = identity >= (0 : Int64) &&
        last_identity >= (0 : Int64) &&
        identity != last_identity
      let rotated_by_content = pos > (0 : Int64) &&
        tail.length() > 0 &&
        !ingest_tail_matches(file, pos, tail)
      if rotated_by_identity || rotated_by_content {
        if pos > 0 {
          println(
            "source rotated or rewritten: " +
            file +
            " (restarting from 0, was " +
            pos.to_string() +
            ")",
          )
        }
        pos = 0
        tail = b""
      }
      if identity >= (0 : Int64) {
        last_identity = identity
      }
      if size < pos {
        pos = 0
        tail = b""
      }
    }
    if size > pos {
      if follow {
        let data = read_from(file, pos)
        let (lines, consumed) = split_complete_lines(data, false)
        let (written, sampled, dup, fb, rate) = ingest_lines(
          dir, lines, opts, dedup, false,
        )
        duplicates = duplicates + dup
        sampled_out = sampled_out + sampled
        sampled_rate = sampled_rate + rate
        ts_fallback = ts_fallback + fb
        total = total + written
        pos = pos + consumed
        tail = ingest_read_tail(file, pos)
        @backend_native.save_named_cursor_tail(
          dir,
          cursor_name,
          pos.reinterpret_as_uint64(),
          tail,
        )
      } else {
        // Offline batch imports can be arbitrarily large. Reading the whole
        // remainder in one `read_at` made memory peak equal the file size (a
        // multi-GB export OOMs the process). Stream fixed-size chunks and
        // ingest every complete line as it arrives; only the trailing partial
        // line rides into the next chunk, so memory stays bounded by the chunk
        // plus one record. The final chunk includes the tail, since a batch
        // file need not end in a newline.
        let f = @backend_native.NativeFileLog::open_readonly(file) catch {
          _ => raise @io.IoError::Invalid("cannot open source file: " + file)
        }
        let mut pending : Bytes = b""
        let mut read_pos = pos
        while read_pos < size {
          let remaining = size - read_pos
          let want = if remaining < INGEST_CHUNK {
            remaining.to_int()
          } else {
            INGEST_CHUNK.to_int()
          }
          let chunk = f.read_at(read_pos, want) catch { _ => b"" }
          if chunk.length() == 0 {
            break
          }
          read_pos = read_pos + chunk.length().to_int64()
          let data = pending + chunk
          let at_end = read_pos >= size
          let (lines, consumed) = split_complete_lines(data, at_end)
          let (written, sampled, dup, fb, rate) = ingest_lines(
            dir, lines, opts, dedup, false,
          )
          duplicates = duplicates + dup
          sampled_out = sampled_out + sampled
          sampled_rate = sampled_rate + rate
          ts_fallback = ts_fallback + fb
          total = total + written
          pos = pos + consumed
          pending = @core.slice(data, consumed.to_int(), data.length())
          tail = ingest_read_tail(file, pos)
          @backend_native.save_named_cursor_tail(
            dir,
            cursor_name,
            pos.reinterpret_as_uint64(),
            tail,
          )
        }
        f.close()
      }
    }
    if follow {
      @backend_native.sleep_ms(interval_ms)
    } else {
      go = false
    }
  }
  let dup_note = if duplicates > 0 {
    " (" + duplicates.to_string() + " duplicates skipped)"
  } else {
    ""
  }
  let sampled_note = if sampled_out > 0 || opts.sampling is Some(_) {
    // Show the rate's observed keep percentage whenever sampling is configured,
    // even when this run dropped nothing: that is how an explicit
    // `--sample-rate 100` (or a run that happened to keep every line) is
    // verified as actually in force.
    " (" +
    sampled_out.to_string() +
    " sampled out, rate keep " +
    actual_rate_keep_pct(
      (total + duplicates).to_int64(),
      sampled_rate.to_int64(),
    ).to_string() +
    "%)"
  } else {
    ""
  }
  let ts_note = if ts_fallback > 0 {
    " (" +
    ts_fallback.to_string() +
    " ts values unparsable, fell back to ingest time)"
  } else {
    ""
  }
  println(
    "ingested " +
    total.to_string() +
    " records" +
    dup_note +
    sampled_note +
    ts_note +
    " (position " +
    pos.to_string() +
    ", cursor " +
    cursor_name +
    ")",
  )
}

///|
/// Record timestamp for a parsed field set: the `--ts-field` value when
/// present and parsable — through `normalize_ts`, so any numeric precision
/// (s/ms/µs/ns), epoch seconds with a fraction, RFC 2822, a bare date or any
/// ISO-8601 zone offset is accepted — else the fallback (arrival order
/// based). Returns `(ts, from_source)`: a record counts as a fallback only
/// when `--ts-field` is configured but the value cannot be parsed — that is
/// the silent failure mode which quietly breaks event-time ordering across
/// time zones. No `--ts-field` at all is a configuration choice, not a
/// parse failure, so those records do not count.
fn ingest_timestamp(
  fields : Array[(Bytes, Bytes)],
  opts : IngestOptions,
  fallback : Int64,
) -> (Int64, Bool) {
  match opts.ts_field_bytes {
    Some(fb) => {
      let mut found : Int64? = None
      for pair in fields {
        if pair.0 == fb {
          found = Some(@core.normalize_ts(pair.1, fallback))
        }
      }
      match found {
        Some(t) => (t, t != fallback)
        None => (fallback, false)
      }
    }
    None => (fallback, true)
  }
}

///|
/// Per-record clock-skew offset from a parsed field (milliseconds), layered
/// on top of the global `--clock-skew`. A missing/unparsable value
/// contributes 0, so mixed sources without the field keep the global
/// behavior.
fn ingest_clock_skew(
  fields : Array[(Bytes, Bytes)],
  opts : IngestOptions,
) -> Int64 {
  match opts.clock_skew_field_bytes {
    Some(name) => {
      let mut out : Int64 = 0
      for pair in fields {
        if pair.0 == name {
          out = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
            _ => (0 : Int64)
          }
        }
      }
      out
    }
    None => (0 : Int64)
  }
}

///|
/// Unified-schema transform for one parsed line: extract the six canonical
/// fields, promote `service` to the record key, re-serialize the standard
/// fields into the value, and pick up the schema timestamp when present.
/// A line with no canonical fields keeps its original key/value (the ts
/// stays None so the regular timestamp path applies).
fn schema_transform(
  key : Bytes,
  value : Bytes,
  fields : Array[(Bytes, Bytes)],
  fallback_ts : Int64,
  key_explicit : Bool,
) -> (Bytes, Bytes, Int64?, Bool) {
  let f = @core.schema_from_fields(fields, fallback_ts)
  let k = match f.service {
    // The service name becomes the record key only when the caller did not
    // pick a key field themselves (2.2 default). An explicit --key-field is
    // the user's uniqueness contract: the kv-superseded pruning treats
    // same-key rewrites as replaceable, so letting the service name
    // overwrite it let `maintain` drop whole segments of history (3.3 fifth
    // round: 40000 unique-id records down to 1524).
    Some(s) => if key_explicit { key } else { s }
    None => key
  }
  let v = @core.schema_value(f)
  // With an explicit key field the service is no longer carried by the key —
  // keep it queryable by prefixing the normalized form (`--service` matches
  // the parsed field through schema_matches; `--indexed` sees the
  // `service=<s>` field column through value_fields).
  let v2 = if v.length() == 0 {
    value
  } else if key_explicit && f.service is Some(s) {
    let prefix = @buffer.Buffer::Buffer()
    prefix.write_bytes(b"service=")
    prefix.write_bytes(s)
    prefix.write_bytes(b" ")
    prefix.write_bytes(v)
    prefix.to_bytes()
  } else {
    v
  }
  (k, v2, f.ts, f.ts_from_source)
}

///|
/// Append parsed lines to the log in batches of `opts.batch_n`, flushing and
/// persisting metadata per batch. With `idempotent`, a line whose (key, value)
/// matches the key's latest live record is recognized as a duplicate delivery
/// and skipped. With a sampling config, lines are filtered at the source
/// (severity, include/exclude rules, deterministic rate). Returns `(written,
/// sampled_out, duplicates, ts_fallback)` — records actually appended, lines
/// the sampler dropped, duplicate deliveries skipped, and records whose
/// source timestamp was unparsable so the arrival time was used instead.

///|
/// Sidecar cache of unique record IDs seen by the dedup path. The log remains
/// authoritative: every deduped record carries its ID in the value, so a tail
/// missed by a crash is rebuilt from the log on the next load.
const DEDUP_FILE : String = "DEDUP"

///|
/// Confirmed batch ids (1.4 批次号): one id per line in `<dir>/BATCHES`,
/// appended with O_APPEND when a push/put-batch carrying that id is admitted.
/// A replayed batch id is skipped wholesale so client retries never duplicate
/// data; the id is recorded only after admission, so a 429 lets the client
/// retry safely.
const BATCHES_FILE : String = "BATCHES"

///|
/// Namespace a batch id by the writing role: two tenants may legitimately use
/// the same client-side batch id, and a directory-wide namespace made the
/// second tenant's batch silently disappear as a "duplicate". The open-local
/// mode (no RBAC) keeps the bare id, so existing BATCHES lines still match;
/// under RBAC the separator is a tab, which `valid_batch_id` already forbids
/// inside a caller-supplied id.
fn batch_key(role : String, id : String) -> String {
  if id.length() == 0 {
    ""
  } else if role.length() == 0 {
    id
  } else {
    role + "\t" + id
  }
}

///|
/// The role name bound to the process environment's MOONLOG_TOKEN, or "" when
/// there is no RBAC file / no matching role (open-local mode). Mirrors
/// `active_scope`, so CLI batch ids share the HTTP server's namespace.
fn active_role_name(dir : String) -> String {
  if !@backend_native.file_exists(dir + "/RBAC") {
    return ""
  }
  let rules = load_rbac_rules(dir)
  let token = match @env.get_env_var("MOONLOG_TOKEN") {
    Some(t) => @utf8.encode(t)
    None => b""
  }
  match @core.rbac_find(rules, token) {
    Some(role) => bytes_to_string(role.name)
    None => ""
  }
}

///|
/// Validate a caller-supplied batch id: non-empty, bounded, single-line.
fn valid_batch_id(id : String) -> Bool {
  id.length() > 0 &&
  id.length() <= 256 &&
  !@core.bytes_contains(@utf8.encode(id), b"\n") &&
  !@core.bytes_contains(@utf8.encode(id), b"\t")
}

///|
/// Load the persisted set of confirmed batch ids into a lookup map.
fn load_batch_ids(dir : String) -> @hashmap.HashMap[String, Int32] {
  let map : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
  let data = @backend_native.read_file(dir + "/" + BATCHES_FILE)
  let mut start = 0
  let mut i = 0
  while i <= data.length() {
    if i == data.length() || data.at(i).to_int() == 10 {
      let line = @core.slice(data, start, i)
      if line.length() > 0 {
        map.set(@utf8.decode_lossy(line), 1)
      }
      start = i + 1
    }
    i = i + 1
  }
  map
}

///|
/// Record a confirmed batch id: O_APPEND one line and remember it in the
/// in-memory set, so later replays of the same batch are skipped wholesale.
fn record_batch_id(
  dir : String,
  ids : @hashmap.HashMap[String, Int32],
  id : String,
) -> Unit raise @io.IoError {
  if ids.get(id) is Some(_) {
    return
  }
  @backend_native.append_file(dir + "/" + BATCHES_FILE, @utf8.encode(id + "\n"))
  ids.set(id, 1)
}

///|
/// Whether `uid` can be stored one-per-line in the sidecar.
fn dedup_uid_ok(uid : Bytes) -> Bool {
  if uid.length() == 0 {
    return false
  }
  let mut i = 0
  while i < uid.length() {
    let c = uid.at(i).to_int()
    if c == 9 || c == 10 || c == 13 {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Pick the explicit unique ID for a parsed line (`--dedup-field`).
fn dedup_uid_from_fields(
  fields : Array[(Bytes, Bytes)],
  opts : IngestOptions,
) -> Bytes? {
  match opts.dedup_field_bytes {
    None => None
    Some(name) => {
      let mut found : Bytes? = None
      for pair in fields {
        if pair.0 == name {
          found = Some(pair.1)
        }
      }
      found
    }
  }
}

///|
/// The ID embedded in a value by the dedup path, or None. The last marker wins
/// so a user value containing `__uid=` cannot shadow ours.
fn dedup_uid_of_value(value : Bytes) -> Bytes? {
  let needle = b"__uid="
  let mut start = -1
  let mut i = 0
  while i + needle.length() <= value.length() {
    let mut same = true
    let mut k = 0
    while k < needle.length() {
      if value.at(i + k) != needle.at(k) {
        same = false
        break
      }
      k = k + 1
    }
    if same {
      start = i + needle.length()
    }
    i = i + 1
  }
  if start < 0 {
    None
  } else {
    Some(@core.slice(value, start, value.length()))
  }
}

///|
/// Append `__uid=<id>` to the value so the dedup set can be rebuilt from the
/// log itself (the sidecar is only a cache).
fn dedup_attach_uid(value : Bytes, uid : Bytes) -> Bytes {
  let marker = b"__uid=" + uid
  if value.length() == 0 {
    marker
  } else {
    value + b" " + marker
  }
}

///|
/// Append `<offset>\t<uid>\n` rows to the sidecar in one fsynced write.
fn dedup_append_entries(
  dir : String,
  entries : Array[(UInt64, Bytes)],
) -> Unit raise @io.IoError {
  if entries.length() == 0 {
    return
  }
  let buf = @buffer.Buffer::Buffer()
  for entry in entries {
    buf.write_bytes(@utf8.encode(entry.0.to_string()))
    buf.write_byte((9 : Int32).to_byte())
    buf.write_bytes(entry.1)
    buf.write_byte((10 : Int32).to_byte())
  }
  @backend_native.append_file(dir + "/" + DEDUP_FILE, buf.to_bytes())
}

///|
/// Load the dedup set for `dir` while holding the directory lock: read the
/// sidecar, then rebuild any tail it missed (records are appended before the
/// sidecar, so a crash can leave it behind).
fn load_dedup_locked(
  dir : String,
  log : CliLog,
) -> @hashmap.HashMap[Bytes, Bool] raise @io.IoError {
  let seen : @hashmap.HashMap[Bytes, Bool] = @hashmap.HashMap::HashMap([])
  let path = dir + "/" + DEDUP_FILE
  let mut scan_from : UInt64 = (0 : UInt64)
  let mut have_sidecar = false
  if @backend_native.file_exists(path) {
    let data = @backend_native.read_file(path)
    // Only complete rows count: a crash-truncated tail is ignored and the
    // log-side scan below rebuilds whatever it covered.
    let (rows, _) = split_complete_lines(data, false)
    for row in rows {
      let mut tab = -1
      let mut i = 0
      while i < row.length() {
        if row.at(i).to_int() == 9 {
          tab = i
          break
        }
        i = i + 1
      }
      if tab > 0 {
        let off_s = @utf8.decode(@core.slice(row, 0, tab)) catch { _ => "0" }
        let off = @string.parse_int64(off_s) catch { _ => (0 : Int64) }
        let uid = @core.slice(row, tab + 1, row.length())
        // A partial append can glue two rows together; a valid uid never
        // carries a tab, so such a row is skipped instead of poisoning `seen`.
        if dedup_uid_ok(uid) {
          seen.set(uid, true)
          let o = off.reinterpret_as_uint64()
          if !have_sidecar || o >= scan_from {
            scan_from = o + (1 : UInt64)
            have_sidecar = true
          }
        }
      }
    }
  }
  // A compact/purge renumbered the offset space below the sidecar's last row:
  // its offsets are stale, so rebuild the log tail from the new head. `seen`
  // keeps every ID the sidecar did carry.
  if have_sidecar && scan_from > log.next_offset() {
    scan_from = 0
  }
  let pending : Array[(UInt64, Bytes)] = []
  log.for_each_while(scan_from, log.next_offset(), rec => {
    match dedup_uid_of_value(rec.value) {
      Some(uid) =>
        if !seen.contains(uid) {
          seen.set(uid, true)
          pending.push((rec.offset, uid))
        }
      None => ()
    }
    true
  })
  dedup_append_entries(dir, pending)
  seen
}

///|
/// Incrementally refreshed dedup state for one ingestion process. `seen` is
/// the in-memory ID set, `file_pos` is how many bytes of `<dir>/DEDUP` this
/// process has consumed, and `scan_from` is the log offset whose embedded
/// `__uid=` markers are already folded in. A long-lived HTTP writer and CLI
/// agents share one directory: refreshing both tails before each window lets
/// each see IDs the others wrote. Loading the set once at startup instead
/// made an HTTP gateway that started before a CLI ingest re-ingest the same
/// ID (measured: records 2 -> 3 for one logical event).
struct DedupState {
  seen : @hashmap.HashMap[Bytes, Bool]
  mut file_pos : Int64
  mut scan_from : UInt64
}

///|
fn load_dedup_state_locked(
  dir : String,
  log : CliLog,
) -> DedupState raise @io.IoError {
  let seen = load_dedup_locked(dir, log)
  let size = @backend_native.file_size(dir + "/" + DEDUP_FILE)
  {
    seen,
    file_pos: if size < 0 {
      0
    } else {
      size
    },
    scan_from: log.next_offset(),
  }
}

///|
/// Load the full dedup state in its own write transaction.
fn load_dedup_state(dir : String) -> DedupState raise @io.IoError {
  run_locked(dir, true, () => {
    let log = open_log(dir)
    let state = load_dedup_state_locked(dir, log)
    close_log(log)
    state
  })
}

///|
/// Fold in IDs written since the last window by another process. The log tail
/// is scanned first: a writer may have landed records but crashed before its
/// DEDUP rows, and a long-lived peer must still recognize those IDs. The
/// sidecar tail is then consumed. Called inside the directory write lock.
fn dedup_refresh(state : DedupState, dir : String, log : CliLog) -> Unit {
  let next = log.next_offset()
  // A compact/purge renumbered the offset space below our cursor: fold from
  // the new head instead of scanning an empty range.
  if state.scan_from > next {
    state.scan_from = 0
  }
  if state.scan_from < next {
    // Only advance the cursor when the whole tail decoded: a read error must
    // leave the range for the next refresh instead of skipping IDs.
    let scanned = try {
      log.for_each_while(state.scan_from, next, rec => {
        match dedup_uid_of_value(rec.value) {
          Some(uid) => state.seen.set(uid, true)
          None => ()
        }
        true
      })
      true
    } catch {
      _ => false
    }
    if scanned {
      state.scan_from = next
    }
  }
  let path = dir + "/" + DEDUP_FILE
  let size = @backend_native.file_size(path)
  let mut from = state.file_pos
  if size >= 0 && size < from {
    // The sidecar was deleted/rebuilt smaller (compact/purge clears it when
    // it renumbers offsets): reread both tails from the head so the compacted
    // offset space cannot hide an ID.
    from = 0
    state.scan_from = 0
  }
  let mut consumed = true
  if size > from {
    let want = size - from
    let data = read_from(path, from)
    let (rows, _) = split_complete_lines(data, false)
    for row in rows {
      let mut tab = -1
      let mut i = 0
      while i < row.length() {
        if row.at(i).to_int() == 9 {
          tab = i
          break
        }
        i = i + 1
      }
      if tab > 0 {
        let uid = @core.slice(row, tab + 1, row.length())
        // A crash-truncated append can glue rows together; a valid uid
        // never contains a tab (dedup_uid_ok enforces that).
        if dedup_uid_ok(uid) {
          state.seen.set(uid, true)
        }
      }
    }
    // A short read leaves the sidecar position behind so the missing rows
    // are retried instead of silently skipped.
    if data.length().to_int64() != want {
      consumed = false
    }
  }
  if consumed {
    state.file_pos = if size < 0 { 0 } else { size }
  }
}

///|
/// Record this process's own window so the next refresh only consumes peers'
/// additions: the IDs it wrote are already in `seen`, and the sidecar rows it
/// just appended do not need to be parsed again.
fn dedup_note_own_write(
  state : DedupState,
  dir : String,
  next_offset : UInt64,
) -> Unit {
  state.scan_from = next_offset
  let size = @backend_native.file_size(dir + "/" + DEDUP_FILE)
  state.file_pos = if size < 0 { 0 } else { size }
}

///|
fn ingest_lines(
  dir : String,
  lines : Array[Bytes],
  opts : IngestOptions,
  dedup : DedupState?,
  skip_sampling : Bool,
) -> (Int32, Int32, Int32, Int32, Int32) raise @io.IoError {
  let ts_base = now_ms()
  let mut written = 0
  let mut sampled_out = 0
  // Subset of `sampled_out` dropped by the proportional --sample-rate, so the
  // observed rate keep percentage can be reported separately from level/rule
  // filtering.
  let mut sampled_rate = 0
  let mut duplicates = 0
  // 2.3 observability: records whose timestamp could not be parsed from the
  // source fell back to the arrival-order time — the silent failure mode
  // that breaks cross-timezone event-time ordering, so it is counted and
  // surfaced by every ingest entry point.
  let mut ts_fallback = 0
  let scope = if opts.skip_scope { None } else { active_scope(dir) }
  let mut i = 0
  // One lock hold and one metadata write per window of up to 16 batches:
  // each metadata flush is an atomic MANIFEST/sidecar update with several
  // fsyncs, so writing it per 256-line chunk made bulk ingest and HTTP
  // backlog drain fsync-bound (measured ~0.4s per chunk on overlay).
  // Long streams still release the directory lock between windows.
  let window = if opts.batch_n > 65536 {
    opts.batch_n
  } else {
    opts.batch_n * 16
  }
  while i < lines.length() {
    let remaining = lines.length() - i
    let window_end = if window < remaining {
      i + window
    } else {
      lines.length()
    }
    let mut window_written = 0
    let mut window_sampled = 0
    let mut window_sampled_rate = 0
    let mut window_duplicates = 0
    let mut window_ts_fallback = 0
    let mut window_bytes : Int64 = 0
    let window_charge : Array[(Bytes, Int64)] = []
    let window_dedup : Array[(UInt64, Bytes)] = []
    run_locked(dir, true, () => {
      // 6.2 write/storage quota: the pre-check runs inside the directory lock
      // (the persisted usage file must not race concurrent writers); the
      // budget is recorded with the actually written bytes after the batch
      // lands. HTTP drain passes skip_quota and was accounted on accept.
      let rule = if opts.skip_quota { None } else { active_quota_rule(dir) }
      let mut pre_bytes : Int64 = 0
      let mut j2 = i
      while j2 < window_end {
        pre_bytes = pre_bytes + lines[j2].length().to_int64()
        j2 = j2 + 1
      }
      match quota_write_error(dir, rule, pre_bytes) {
        Some(msg) => raise @io.IoError::Invalid(msg)
        None => ()
      }
      let log = open_log_sync(dir, opts.partition_ms, opts.sync)
      // 1.4 cross-process dedup: fold in IDs another writer (a CLI ingest or
      // the HTTP gateway) landed since our previous window, so a duplicate
      // delivered to a different process is still recognized.
      match dedup {
        Some(d) => dedup_refresh(d, dir, log)
        None => ()
      }
      let mut j = i
      while j < window_end {
        // Keep the --batch durability boundary (fsync per batch) while the
        // log itself is opened once per window.
        let chunk_end = if j + opts.batch_n < window_end {
          j + opts.batch_n
        } else {
          window_end
        }
        while j < chunk_end {
          let (raw_k, raw_v, fields) = parse_ingest_line(lines[j], opts)
          let (k, v, schema_ts, schema_ts_source) = if opts.schema {
            schema_transform(
              raw_k,
              raw_v,
              fields,
              ts_base + j.to_int64(),
              opts.key_field_explicit,
            )
          } else {
            (raw_k, raw_v, None, false)
          }
          if !scope_allows_key(scope, k) {
            record_scope_denied(dir, "ingest", k)
            raise @io.IoError::Invalid(
              "permission denied: key '" +
              bytes_to_string(k) +
              "' is outside the role's data scope",
            )
          }
          // 2.4: mask sensitive content and append enrichment metadata before
          // the value reaches the log, so nothing sensitive lands on disk and
          // idempotent re-delivery sees the same (key, value).
          let v_masked = if opts.mask {
            @core.mask_sensitive(v, opts.mask_extra)
          } else {
            v
          }
          let v = match opts.meta_bytes {
            Some(m) =>
              if v_masked.length() == 0 {
                m
              } else {
                v_masked + b" " + m
              }
            None => v_masked
          }
          let keep = if skip_sampling {
            true
          } else {
            match opts.sampling {
              Some(cfg) =>
                match @core.sampling_reason(lines[j], fields, cfg) {
                  None => true
                  Some(@core.SampleDrop::Rate) => {
                    window_sampled_rate = window_sampled_rate + 1
                    false
                  }
                  Some(_) => false
                }
              None => true
            }
          }
          let uid = match dedup {
            Some(_) =>
              match dedup_uid_from_fields(fields, opts) {
                Some(u) =>
                  if dedup_uid_ok(u) {
                    Some(u)
                  } else {
                    raise @io.IoError::Invalid(
                      "dedup id contains a tab/newline: " +
                      (@utf8.decode(u) catch { _ => "" }),
                    )
                  }
                None => None
              }
            None => None
          }
          let duplicate = match (dedup, uid) {
            (Some(d), Some(u)) => d.seen.contains(u)
            _ => false
          }
          if !keep {
            window_sampled = window_sampled + 1
          } else if duplicate {
            window_duplicates = window_duplicates + 1
          } else {
            let v = match uid {
              Some(u) => dedup_attach_uid(v, u)
              None => v
            }
            let (raw_ts, ts_from_source) = match schema_ts {
              // A schema ts field that failed to parse falls back to the
              // arrival time; schema_from_fields reports that through
              // ts_from_source so the run counts ts_fallback instead of
              // silently claiming a source event time (2.3).
              Some(t) => (t, schema_ts_source)
              None => ingest_timestamp(fields, opts, ts_base + j.to_int64())
            }
            // 2.3 clock-skew correction: a fixed offset (ms) applied to every
            // record timestamp, compensating a slow/fast source clock.
            let rec_ts = raw_ts +
              opts.clock_skew_ms +
              ingest_clock_skew(fields, opts)
            let mut wrote = false
            let mut off : UInt64 = (0 : UInt64)
            if opts.idempotent {
              let (added, existing) = log.append_idempotent(k, v, rec_ts)
              if added {
                wrote = true
                off = existing
              } else {
                window_duplicates = window_duplicates + 1
              }
            } else {
              off = log.append(k, v, rec_ts)
              wrote = true
            }
            if wrote {
              window_written = window_written + 1
              if !ts_from_source {
                window_ts_fallback = window_ts_fallback + 1
              }
              window_bytes = window_bytes + (k.length() + v.length()).to_int64()
              window_charge.push((k, (k.length() + v.length()).to_int64()))
              match (dedup, uid) {
                (Some(d), Some(u)) => {
                  d.seen.set(u, true)
                  window_dedup.push((off, u))
                }
                _ => ()
              }
            }
          }
          j = j + 1
        }
        log.flush()
      }
      @backend_native.flush_meta(dir, log)
      let next = log.next_offset()
      close_log(log)
      dedup_append_entries(dir, window_dedup)
      match dedup {
        Some(d) => dedup_note_own_write(d, dir, next)
        None => ()
      }
      quota_record_write(dir, rule, window_bytes)
      quota_charge_storage_keys(dir, window_charge)
    })
    written = written + window_written
    sampled_out = sampled_out + window_sampled
    sampled_rate = sampled_rate + window_sampled_rate
    duplicates = duplicates + window_duplicates
    ts_fallback = ts_fallback + window_ts_fallback
    i = window_end
  }
  (written, sampled_out, duplicates, ts_fallback, sampled_rate)
}

///|
/// Split a comma-separated CLI value into parts (empty trailing parts kept;
/// callers filter as needed).
fn split_comma(s : String) -> Array[String] {
  let parts : Array[String] = []
  let mut cur = StringBuilder()
  for ch in s {
    if ch == ',' {
      parts.push(cur.to_string())
      cur = StringBuilder()
    } else {
      cur.write_char(ch)
    }
  }
  parts.push(cur.to_string())
  parts
}

///|
/// Encode the non-empty parts of a comma-separated list as Bytes entries.
fn csv_to_bytes_list(s : String) -> Array[Bytes] {
  let arr : Array[Bytes] = []
  for part in split_comma(s) {
    if part.length() > 0 {
      arr.push(@utf8.encode(part))
    }
  }
  arr
}

///|
/// Encode comma-separated `k=v` pairs into a single `k1=v1 k2=v2` bytes
/// sequence appended to every record value (2.4 field enrichment: env,
/// version, region and other deployment metadata).
fn parse_meta_pairs(s : String) -> Bytes raise @io.IoError {
  let buf = @buffer.Buffer::Buffer()
  let mut first = true
  for part in split_comma(s) {
    let kb = StringBuilder()
    let vb = StringBuilder()
    let mut side = 0
    for ch in part {
      if side == 0 {
        if ch == '=' {
          side = 1
        } else {
          kb.write_char(ch)
        }
      } else {
        vb.write_char(ch)
      }
    }
    if side != 1 || kb.to_string().length() == 0 {
      raise @io.IoError::Invalid(
        "invalid meta pair: " + part + " (expected k=v)",
      )
    }
    if !first {
      buf.write_bytes(b" ")
    }
    first = false
    buf.write_bytes(@utf8.encode(kb.to_string()))
    buf.write_bytes(b"=")
    buf.write_bytes(@utf8.encode(vb.to_string()))
  }
  buf.to_bytes()
}

///|
/// Parse the sampling options shared by `ingest` and `http`: `--min-level`,
/// `--level-field`, `--sample-rate`, `--include`, `--exclude`. Returns None
/// when no sampling knob was given (the zero-overhead path).
fn parse_sampling_config(
  min_level_str : String?,
  level_field_str : String?,
  sample_rate_str : String?,
  include_str : String?,
  exclude_str : String?,
) -> @core.SamplingConfig? raise @io.IoError {
  let min_level = match min_level_str {
    Some(s) =>
      match s {
        "debug" => 0
        "info" => 1
        "warn" => 2
        "warning" => 2
        "error" => 3
        "fatal" => 4
        _ =>
          raise @io.IoError::Invalid(
            "invalid level: " + s + " (debug|info|warn|error|fatal)",
          )
      }
    None => -1
  }
  let rate = match sample_rate_str {
    Some(s) => {
      let r = @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid sample rate: " + s)
      }
      if r < 0 || r > 100 {
        raise @io.IoError::Invalid("sample rate must be 0-100")
      }
      r
    }
    None => 100
  }
  let include_bytes = match include_str {
    Some(s) => @utf8.encode(s)
    None => b""
  }
  let exclude_bytes = match exclude_str {
    Some(s) => @utf8.encode(s)
    None => b""
  }
  // Empty = auto-detect: `level`, `severity`, `severity_text`, `lvl`,
  // `loglevel` and flattened `log.level`, all case-insensitive. An explicit
  // `--level-field` narrows the lookup to that name.
  let level_field = @utf8.encode(
    match level_field_str {
      Some(f) => f
      None => ""
    },
  )
  // An explicitly configured `--sample-rate 100` is a real sampling rule (keep
  // everything): returning None made /stats print `sampling:null`, so the
  // operator could not verify the configured rate was in force. Only a truly
  // flag-less run keeps the zero-overhead path.
  let explicit = min_level_str is Some(_) ||
    sample_rate_str is Some(_) ||
    include_str is Some(_) ||
    exclude_str is Some(_)
  if !explicit {
    return None
  }
  Some({
    min_level,
    level_field,
    sample_rate: rate,
    include_text: include_bytes,
    exclude_text: exclude_bytes,
  })
}

///|
/// Apply the sampling pipeline to raw lines before they enter the HTTP queue.
/// Returns the kept lines and how many were sampled out.
fn sampling_filter_lines(
  lines : Array[Bytes],
  opts : IngestOptions,
) -> (Array[Bytes], Int32, Int32) {
  match opts.sampling {
    None => (lines, 0, 0)
    Some(cfg) => {
      let kept : Array[Bytes] = []
      let mut dropped = 0
      // Dropped specifically by the proportional rate; the rest were filtered
      // by level/include/exclude. Reported separately so "the configured rate
      // actually applies" is observable.
      let mut rate_dropped = 0
      for line in lines {
        let (_, _, fields) = parse_ingest_line(line, opts)
        match @core.sampling_reason(line, fields, cfg) {
          None => kept.push(line)
          Some(@core.SampleDrop::Rate) => {
            dropped = dropped + 1
            rate_dropped = rate_dropped + 1
          }
          Some(_) => dropped = dropped + 1
        }
      }
      (kept, dropped, rate_dropped)
    }
  }
}

///|
/// `--fifo` subscribes to a named pipe. A regular file (or a directory) is not
/// a stream: its EOF is indistinguishable from a closed writer, so the
/// subscription loop reopens it and ingests the same bytes from offset 0 on
/// every cycle — a mistyped path silently turns one file into an unbounded
/// duplicate flood. Validate the source before the first blocking open so that
/// mistake fails loudly instead of filling the directory.
fn fifo_source_error(path : String) -> String? {
  if !@backend_native.file_exists(path) {
    return Some("source FIFO not found: " + path)
  }
  if @backend_native.path_is_dir(path) {
    return Some("source is a directory: " + path)
  }
  if !@backend_native.path_is_fifo(path) {
    return Some("source is not a FIFO (--fifo expects a named pipe): " + path)
  }
  None
}

///|
/// Subscribe to a FIFO (named pipe): block until a writer appears, ingest the
/// complete lines it writes until it closes, then wait for the next writer.
/// A partially written trailing line is held until the following chunk.
/// SIGTERM/SIGINT is handled cooperatively: the blocking open/read is
/// interrupted (EINTR), the loop notices the shutdown flag, flushes what has
/// already been written and exits cleanly instead of dying by signal.
fn cmd_ingest_fifo(
  dir : String,
  path : String,
  opts : IngestOptions,
) -> Unit raise @io.IoError {
  @backend_native.install_shutdown_handler()
  match fifo_source_error(path) {
    Some(msg) => raise @io.IoError::Invalid(msg)
    None => ()
  }
  let dedup = match opts.dedup_field_bytes {
    Some(_) => Some(load_dedup_state(dir))
    None => None
  }
  let mut total = 0
  let mut sampled = 0
  // Lines dropped specifically by --sample-rate (subset of sampled).
  let mut sampled_rate = 0
  let mut duplicates = 0
  let mut ts_fallback = 0
  while !@backend_native.shutdown_requested() {
    let fd = @backend_native.open_read_blocking(path)
    if fd < 0 {
      if @backend_native.shutdown_requested() {
        break
      }
      raise @io.IoError::Syscall(fd)
    }
    let mut leftover = b""
    let mut eof = false
    while !eof && !@backend_native.shutdown_requested() {
      let chunk = @backend_native.read_blocking(fd, 4096)
      if chunk.length() == 0 {
        // EOF (writer closed) or an interrupted read; a pending shutdown
        // leaves the loop and closes the descriptor below.
        eof = true
      } else {
        let data = leftover + chunk
        let (lines, consumed) = split_complete_lines(data, false)
        leftover = @core.slice(data, consumed.to_int(), data.length())
        if lines.length() > 0 {
          let (written, dropped, dup, fb, rate) = ingest_lines(
            dir, lines, opts, dedup, false,
          )
          total = total + written
          sampled = sampled + dropped
          sampled_rate = sampled_rate + rate
          duplicates = duplicates + dup
          ts_fallback = ts_fallback + fb
        }
      }
    }
    // A writer that closes without a trailing newline still sent one final
    // record. The tail used to be held for "the next chunk" and then dropped
    // when the writer closed (or concatenated with the next writer's first
    // line). Flush it as its own record on EOF instead. A shutdown that
    // interrupts the blocking read also arrives here with bytes already
    // consumed from the pipe: a pipe cannot be re-read, so dropping them
    // would lose the producer's last line — flush regardless of the flag.
    if leftover.length() > 0 {
      let (written, dropped, dup, fb, rate) = ingest_lines(
        dir,
        [leftover],
        opts,
        dedup,
        false,
      )
      total = total + written
      sampled = sampled + dropped
      sampled_rate = sampled_rate + rate
      duplicates = duplicates + dup
      ts_fallback = ts_fallback + fb
      leftover = b""
    }
    @backend_native.close_fd(fd)
    if @backend_native.shutdown_requested() {
      break
    }
    println("ingested " + total.to_string() + " records (fifo " + path + ")")
  }
  println(
    "moonlog fifo shut down (" +
    total.to_string() +
    " written / " +
    sampled.to_string() +
    " sampled out (keep " +
    actual_sample_rate_pct(total.to_int64(), sampled.to_int64()).to_string() +
    "%, rate keep " +
    actual_rate_keep_pct(
      (total + duplicates).to_int64(),
      sampled_rate.to_int64(),
    ).to_string() +
    "%) / " +
    duplicates.to_string() +
    " duplicates / " +
    ts_fallback.to_string() +
    " ts fallback, " +
    path +
    ")",
  )
}

///|
/// Index just past the header terminator (`\r\n\r\n`), or -1 when not yet seen.
fn find_header_end(data : Bytes) -> Int32 {
  let mut i = 0
  while i + 3 < data.length() {
    if data.at(i).to_int() == 13 &&
      data.at(i + 1).to_int() == 10 &&
      data.at(i + 2).to_int() == 13 &&
      data.at(i + 3).to_int() == 10 {
      return i + 4
    }
    i = i + 1
  }
  -1
}

///|
/// Write one HTTP response with a JSON (or plain) body and close the
/// connection (`Connection: close`).
fn http_respond(conn : Int32, status : Int32, body : String) -> Unit {
  let reason = if status == 200 {
    "OK"
  } else if status == 202 {
    "Accepted"
  } else if status == 400 {
    "Bad Request"
  } else if status == 401 {
    "Unauthorized"
  } else if status == 403 {
    "Forbidden"
  } else if status == 404 {
    "Not Found"
  } else if status == 411 {
    "Length Required"
  } else if status == 413 {
    "Payload Too Large"
  } else if status == 429 {
    "Too Many Requests"
  } else if status == 500 {
    "Internal Server Error"
  } else {
    "Error"
  }
  let retry = if status == 429 { "Retry-After: 1\r\n" } else { "" }
  let body_bytes = @utf8.encode(body)
  let head = "HTTP/1.1 " +
    status.to_string() +
    " " +
    reason +
    "\r\n" +
    retry +
    "Content-Type: application/json\r\nContent-Length: " +
    body_bytes.length().to_string() +
    "\r\nConnection: close\r\n\r\n"
  ignore(@backend_native.conn_write(conn, @utf8.encode(head)))
  ignore(@backend_native.conn_write(conn, body_bytes))
}

///|
/// One queued push line plus the batch key it arrived under (empty when the
/// request carried no X-Batch-Id). The batch is confirmed only once every line
/// of it has actually landed, so a crash between 202 and the drain leaves the
/// batch unconfirmed and a replay is re-ingested instead of skipped.
struct QLine {
  line : Bytes
  batch : String
}

///|
/// Bounded in-flight queue for the HTTP push server: received lines wait here
/// while the writer drains them in batches of `batch`. When a request would
/// exceed `capacity`, it is rejected with 429 (explicit backpressure — the
/// client retries, nothing is dropped silently). Sustained backlog beyond
/// `alert_threshold` raises a warning and increments `alerts`.
struct HttpQueue {
  // Confirmed batch ids (1.4): loaded once at startup from <dir>/BATCHES and
  // only added to once every line of the batch has actually landed. A replay
  // of a still-in-flight batch is answered as duplicate from `inflight`
  // without enqueueing it twice.
  batch_ids : @hashmap.HashMap[String, Int32]
  // Batch key -> lines still queued for it. The batch is moved into
  // `batch_ids` (and appended to BATCHES) when the counter reaches zero.
  inflight : @hashmap.HashMap[String, Int32]
  mut lines : Array[QLine]
  mut head : Int32
  mut pending : Int32
  capacity : Int32
  batch : Int32
  alert_threshold : Int32
  // Byte-budget alert threshold, scaled by the same ratio as the line
  // threshold. Without it a queue whose lines are few but huge can hit the
  // byte budget (429 backpressure) while `pending` never approaches the line
  // threshold — overload with no backlog warning (1.3).
  alert_bytes : Int64
  mut alerts : Int32
  // Backlog alert state machine: alert once when the backlog crosses the
  // threshold and resolve once when it drains, instead of printing on every
  // drain batch (a sustained backlog used to emit one WARN per 256 lines).
  mut backlog_active : Bool
  mut backlog_since : Int64
  mut peak_pending : Int32
  // Explicit backpressure counters: requests/lines rejected with 429 because
  // the queue or its byte budget was full (client retries, nothing dropped).
  mut rejected_requests : Int64
  mut rejected_lines : Int64
  // Optional byte budget in addition to the line capacity (0 = unlimited),
  // so many large lines cannot evict the memory the line count allows.
  capacity_bytes : Int64
  mut pending_bytes : Int64
  // End-to-end counters for the push path: lines accepted into the queue,
  // lines actually written by the drain, and lines dropped by the sampler.
  // accepted - written - sampled is the in-flight/duplicate remainder.
  mut accepted : Int64
  mut written : Int64
  mut sampled : Int64
  // Subset of `sampled` dropped by the proportional --sample-rate (the rest
  // came from level/include/exclude), so /stats can report the rate's observed
  // keep percentage independently.
  mut sampled_rate : Int64
  mut duplicates : Int64
  // 2.3 observability: drained records whose source timestamp was unparsable
  // and fell back to the drain time (surfaced via /stats and the final
  // summary, so cross-timezone ordering breakage is visible).
  mut ts_fallback : Int64
  // Unique-ID dedup state (loaded at startup when --dedup-field is set and
  // refreshed from the log/DEDUP tails before every drain window, so IDs a CLI
  // ingest wrote meanwhile are recognized too); the drain skips repeats.
  dedup : DedupState?
  opts : IngestOptions
  // 6.2 per-tenant write/storage quota policy, loaded once at startup.
  quota_rules : Array[@core.QuotaRule]
  // 6.4 self-monitoring: the enqueue time of the queue-head line (how long
  // the oldest buffered lines have waited) and the last snapshot report ts.
  mut head_ts : Int64
  mut last_report : Int64
  // 1.3 drain failure protection: a failed batch stays at the head and is
  // retried (nothing accepted with 202 is dropped), one WARN per episode,
  // cumulative failures surfaced via /stats and the shutdown summary.
  mut drain_errors : Int64
  mut drain_alert_active : Bool
}

///|
/// Offer `lines` to the queue; false when they would exceed the capacity.
fn http_queue_enqueue(
  q : HttpQueue,
  lines : Array[Bytes],
  bytes : Int64,
  batch : String,
) -> Bool {
  if q.pending + lines.length() > q.capacity {
    return false
  }
  if q.capacity_bytes > (0 : Int64) &&
    q.pending_bytes + bytes > q.capacity_bytes {
    return false
  }
  if q.pending == 0 {
    // The queue just emptied (or starts): the head's enqueue time anchors
    // the oldest-line lag reported to self-monitoring (6.4).
    q.head_ts = now_ms()
  }
  for line in lines {
    q.lines.push({ line, batch, })
  }
  if batch.length() > 0 {
    let queued = match q.inflight.get(batch) {
      Some(n) => n
      None => 0
    }
    q.inflight.set(batch, queued + lines.length())
  }
  q.pending = q.pending + lines.length()
  q.pending_bytes = q.pending_bytes + bytes
  if q.pending > q.peak_pending {
    q.peak_pending = q.pending
  }
  // M182: check the backlog alert right after the enqueue — the fast drain
  // (M145) can consume an entire queue within one round, so a
  // drain-boundary-only check never observes the backlog and small queues
  // never alerted even when full.
  http_backlog_check(q)
  true
}

///|
/// Effective backlog-alert threshold. A threshold at or above the line
/// capacity can never be exceeded (`pending` never passes `capacity`), so an
/// explicit `--backlog-alert 5000 --queue 50` used to silence the alert the
/// requirement guarantees. Clamp to `capacity - 1` so a full queue still
/// crosses it; negative values pass through for the startup validation.
fn effective_backlog_threshold(requested : Int32, capacity : Int32) -> Int32 {
  if requested < 0 {
    return requested
  }
  let ceiling = if capacity > 1 { capacity - 1 } else { 0 }
  if requested > ceiling {
    ceiling
  } else {
    requested
  }
}

///|
/// Byte-budget alert threshold, scaled by the same ratio as the line
/// threshold. Kept as a separate value because a queue can be nearly empty by
/// line count and still full by bytes (large lines), which is exactly the
/// overload shape the byte budget exists for.
fn scaled_alert_bytes(
  capacity_bytes : Int64,
  threshold : Int32,
  capacity : Int32,
) -> Int64 {
  if capacity_bytes <= (0 : Int64) || capacity <= 0 || threshold <= 0 {
    return (0 : Int64)
  }
  let cap = capacity.to_int64()
  let t = threshold.to_int64()
  capacity_bytes / cap * t + capacity_bytes % cap * t / cap
}

///|
/// Backlog alert state machine (1.3): one WARN/RESOLVED pair per episode.
/// Called both after an enqueue and after a drain batch — the fast drain
/// (M145: a full queue is consumed within one round) means a
/// drain-boundary-only check never observes the backlog, so small queues
/// never alerted even when full.
fn http_backlog_check(q : HttpQueue) -> Unit {
  let over_lines = q.pending > q.alert_threshold
  let over_bytes = q.capacity_bytes > (0 : Int64) &&
    q.pending_bytes > q.alert_bytes
  let over = over_lines || over_bytes
  let bytes_note = if q.capacity_bytes > (0 : Int64) {
    " / " + q.pending_bytes.to_string() + " bytes"
  } else {
    ""
  }
  let threshold_note = if q.capacity_bytes > (0 : Int64) {
    " lines / " + q.alert_bytes.to_string() + " bytes"
  } else {
    ""
  }
  if !q.backlog_active && over {
    q.backlog_active = true
    q.backlog_since = now_ms()
    q.alerts = q.alerts + 1
    println(
      "WARN backlog " +
      q.pending.to_string() +
      " lines" +
      bytes_note +
      " (threshold " +
      q.alert_threshold.to_string() +
      threshold_note +
      "), peak " +
      q.peak_pending.to_string() +
      " lines",
    )
  } else if q.backlog_active && !over {
    q.backlog_active = false
    println(
      "RESOLVED backlog drained to " +
      q.pending.to_string() +
      " lines" +
      bytes_note +
      " after " +
      (now_ms() - q.backlog_since).to_string() +
      " ms (peak " +
      q.peak_pending.to_string() +
      " lines)",
    )
  }
}

///|
/// 6.4 self-monitoring snapshot: atomically persist the writer's in-flight
/// state to `<dir>/SELFMON/http.json` so the independent `selfmon` command
/// can observe backlog and head lag without the writer process being
/// introspectable. Failures are swallowed — monitoring must not break the
/// writer.
fn selfmon_report_http(dir : String, q : HttpQueue) -> Unit {
  ignore(@backend_native.ensure_dir(dir + "/SELFMON"))
  let now = now_ms()
  let lag = if q.head_ts > 0 { now - q.head_ts } else { 0 }
  let line = "{\"ts\":" +
    now.to_string() +
    ",\"writer\":\"http\",\"pending\":" +
    q.pending.to_string() +
    ",\"head_lag_ms\":" +
    lag.to_string() +
    ",\"backlog_alerts\":" +
    q.alerts.to_string() +
    ",\"pending_peak\":" +
    q.peak_pending.to_string() +
    ",\"rejected_lines\":" +
    q.rejected_lines.to_string() +
    ",\"drain_errors\":" +
    q.drain_errors.to_string() +
    "}"
  ignore(
    @backend_native.write_file(dir + "/SELFMON/http.json", @utf8.encode(line)) catch {
      _ => ()
    },
  )
}

///|
/// Write one batch from the queue head, compact the backing array periodically,
/// and raise a warning when the backlog exceeds the alert threshold.

///|
/// Actual keep-rate of source sampling (1.5 "采样率实际生效"): written lines
/// over total inbound lines, in percent. 0 when nothing arrived yet.
pub fn actual_sample_rate_pct(written : Int64, sampled : Int64) -> Int64 {
  let total = written + sampled
  if total <= (0 : Int64) {
    (0 : Int64)
  } else {
    written * (100 : Int64) / total
  }
}

///|
/// Observed keep-rate of the proportional `--sample-rate` alone: lines that
/// passed level/include/exclude and were then kept by the rate, over all lines
/// that reached the rate decision. This is the number that must track the
/// configured percentage; the combined `keep_rate_pct` cannot (it also folds
/// in level and rule filtering).
fn actual_rate_keep_pct(kept : Int64, rate_dropped : Int64) -> Int64 {
  let total = kept + rate_dropped
  if total <= (0 : Int64) {
    // No line reached the rate decision (everything was filtered by level or
    // include/exclude) or nothing arrived yet: report full retention for the
    // rate dimension. Returning 0 made a `--sample-rate 50` run whose lines
    // were all below level look like "the rate dropped everything", the exact
    // misreading this observability field exists to prevent.
    (100 : Int64)
  } else {
    kept * (100 : Int64) / total
  }
}

///|
/// JSON object describing the sampling configuration in force plus the
/// observed keep rates, so "the configured rate actually applies" is
/// verifiable from /stats instead of being hand-computed from counters.
/// `rate_keep_pct` isolates the proportional sampler; `keep_rate_pct` remains
/// the overall (level + rule + rate) retention.
fn sampling_stats_json(
  cfg : @core.SamplingConfig?,
  accepted : Int64,
  written : Int64,
  sampled : Int64,
  rate_dropped : Int64,
) -> String {
  match cfg {
    Some(c) =>
      "{\"min_level\":" +
      c.min_level.to_string() +
      ",\"sample_rate\":" +
      c.sample_rate.to_string() +
      ",\"include\":" +
      (if c.include_text.length() > 0 { "true" } else { "false" }) +
      ",\"exclude\":" +
      (if c.exclude_text.length() > 0 { "true" } else { "false" }) +
      ",\"keep_rate_pct\":" +
      actual_sample_rate_pct(written, sampled).to_string() +
      ",\"level_or_rule_dropped\":" +
      (if sampled > rate_dropped {
        sampled - rate_dropped
      } else {
        (0 : Int64)
      }).to_string() +
      ",\"rate_dropped\":" +
      rate_dropped.to_string() +
      ",\"rate_keep_pct\":" +
      // `accepted` is exactly what passed level/include/exclude and was then
      // kept by the rate, so accepted/(accepted+rate_dropped) is the rate's
      // observed keep percentage.
      actual_rate_keep_pct(accepted, rate_dropped).to_string() +
      "}"
    None => "null"
  }
}

///|
/// Short human-readable form of an IO error, matching the CLI error channel,
/// so a failed drain can report what broke without terminating the server.
fn io_error_text(e : @io.IoError) -> String {
  match e {
    @io.IoError::Closed => "io closed"
    @io.IoError::OutOfBounds(o) => "out of bounds " + o.to_string()
    @io.IoError::Corrupt(o) => "corrupt at " + o.to_string()
    @io.IoError::Syscall(c) => "syscall " + c.to_string()
    @io.IoError::Invalid(m) => m
  }
}

///|
/// Write one batch from the queue head and return whether it landed.
///
/// The batch is dequeued only after a successful write. The previous order
/// removed it first, so any drain error (a payload that passed admission but
/// fails parsing, a disk fault, ...) silently dropped lines already
/// acknowledged with 202 — the exact failure 1.3 forbids. A failed batch now
/// stays at the head, is retried next round, and the queue capacity provides
/// the backpressure (429) instead of dropping acknowledged data.
fn http_queue_drain(q : HttpQueue, dir : String) -> Bool {
  if q.pending <= 0 {
    return true
  }
  let take = if q.pending < q.batch { q.pending } else { q.batch }
  let chunk : Array[QLine] = []
  let payload : Array[Bytes] = []
  let mut i = 0
  let mut freed_bytes : Int64 = 0
  while i < take {
    let item = q.lines[q.head + i]
    chunk.push(item)
    payload.push(item.line)
    freed_bytes = freed_bytes + item.line.length().to_int64()
    i = i + 1
  }
  let result = try {
    let (batch_written, _, batch_dup, batch_ts_fb, _) = ingest_lines(
      dir,
      payload,
      q.opts,
      q.dedup,
      true,
    )
    Some((batch_written, batch_dup, batch_ts_fb))
  } catch {
    e => {
      q.drain_errors = q.drain_errors + (1 : Int64)
      if !q.drain_alert_active {
        q.drain_alert_active = true
        println(
          "ERROR drain failed: " +
          io_error_text(e) +
          " (pending " +
          q.pending.to_string() +
          " lines kept, retrying)",
        )
      }
      // Keep the independent selfmon snapshot fresh during the failure too:
      // otherwise it would keep reporting the last successful pending value
      // while the queue actually keeps growing.
      if now_ms() - q.last_report >= 1000 {
        q.last_report = now_ms()
        selfmon_report_http(dir, q)
      }
      None
    }
  }
  match result {
    None => false
    Some((batch_written, batch_dup, batch_ts_fb)) => {
      q.head = q.head + take
      q.pending = q.pending - take
      q.pending_bytes = q.pending_bytes - freed_bytes
      q.written = q.written + batch_written.to_int64()
      q.duplicates = q.duplicates + batch_dup.to_int64()
      q.ts_fallback = q.ts_fallback + batch_ts_fb.to_int64()
      // 1.4: confirm batch keys only now that every line of this chunk landed.
      // Confirming at admission (the old behavior) made a crash between 202
      // and the drain leave BATCHES claiming the batch was written, so the
      // client's replay was answered "duplicate" and the data was lost.
      let landed_per_batch : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([],
      )
      for item in chunk {
        if item.batch.length() > 0 {
          let n = match landed_per_batch.get(item.batch) {
            Some(v) => v
            None => 0
          }
          landed_per_batch.set(item.batch, n + 1)
        }
      }
      landed_per_batch.each(fn(key, landed) {
        let remaining = match q.inflight.get(key) {
          Some(n) => n - landed
          None => 0
        }
        if remaining <= 0 {
          q.inflight.set(key, 0)
          // The data is already durable; a BATCHES write failure only means a
          // replay may be re-ingested (duplicate, never lost), so it must not
          // fail the drain.
          record_batch_id(dir, q.batch_ids, key) catch {
            _ => ()
          }
        } else {
          q.inflight.set(key, remaining)
        }
      })
      if q.drain_alert_active {
        q.drain_alert_active = false
        println(
          "RESOLVED drain recovered after " +
          q.drain_errors.to_string() +
          " failed attempts (no accepted lines were dropped)",
        )
      }
      if q.head > 4096 && q.head * 2 > q.lines.length() {
        let rest : Array[QLine] = []
        let mut j = q.head
        while j < q.lines.length() {
          rest.push(q.lines[j])
          j = j + 1
        }
        q.lines = rest
        q.head = 0
      }
      // M182: the same alert check also runs after the enqueue, because one
      // drain round can consume the whole queue (see http_backlog_check).
      http_backlog_check(q)
      // 6.4: report the writer snapshot at most once a second so the
      // independent selfmon command sees backlog without adding per-batch
      // fsync cost.
      if now_ms() - q.last_report >= 1000 {
        q.last_report = now_ms()
        selfmon_report_http(dir, q)
      }
      true
    }
  }
}

///|
/// Handle one HTTP connection: read the head and body, route, respond. POST
/// payloads are buffered into `q` (the drain loop writes them); the writer's
/// parsing options live with the queue.
fn handle_http_connection(
  dir : String,
  conn : Int32,
  q : HttpQueue,
) -> Unit raise @io.IoError {
  // Bound a stalled client: without this a slowloris-style partial request
  // blocks the serial accept loop (and the queue drain with it). The per-read
  // timeout stops a silent peer; the wall-clock deadline also stops one that
  // keeps dribbling bytes forever.
  @backend_native.conn_set_timeouts(conn, 5000, 5000)
  let deadline = now_ms() + 10000
  let mut head = b""
  let mut header_end = -1
  let mut rounds = 0
  while header_end < 0 && rounds < 16 && now_ms() < deadline {
    let chunk = @backend_native.conn_read(conn, 4096)
    if chunk.length() == 0 {
      break
    }
    head = head + chunk
    header_end = find_header_end(head)
    rounds = rounds + 1
  }
  if header_end < 0 {
    http_respond(conn, 400, "{\"error\":\"bad request\"}")
    return
  }
  let request = match
    @core.parse_http_request(@core.slice(head, 0, header_end)) {
    Some(r) => r
    None => {
      http_respond(conn, 400, "{\"error\":\"bad request line\"}")
      return
    }
  }
  let mut body = @core.slice(head, header_end, head.length())
  if request.chunked {
    // A chunked upload carries no Content-Length: read until the terminating
    // zero-size chunk arrives, then use the de-framed payload. The chunk
    // framing itself is never parsed as log text — that used to land garbage
    // records (chunk sizes, CRLFs) in the store with a 202 response.
    let mut finished = false
    let mut decoded = b""
    while !finished {
      match @core.decode_chunked_body(body) {
        @core.ChunkedBody::Complete(d) => {
          decoded = d
          finished = true
        }
        @core.ChunkedBody::Malformed => {
          http_respond(conn, 400, "{\"error\":\"malformed chunked body\"}")
          return
        }
        @core.ChunkedBody::NeedMore => {
          if now_ms() >= deadline || body.length() >= 1_048_576 {
            http_respond(
              conn, 400, "{\"error\":\"incomplete or oversized chunked body\"}",
            )
            return
          }
          // Best-effort while the body streams in: a failed batch stays
          // queued for the main loop to retry.
          ignore(http_queue_drain(q, dir))
          let chunk = @backend_native.conn_read(conn, 4096)
          if chunk.length() == 0 {
            http_respond(conn, 400, "{\"error\":\"incomplete chunked body\"}")
            return
          }
          body = body + chunk
        }
      }
    }
    body = decoded
  } else {
    while body.length() < request.content_length &&
          body.length() < 1_048_576 &&
          now_ms() < deadline {
      // Keep writing buffered lines while the body streams in, so a large
      // upload does not starve the disk writer. A failed batch stays queued
      // for the main loop to retry.
      ignore(http_queue_drain(q, dir))
      let chunk = @backend_native.conn_read(conn, 4096)
      if chunk.length() == 0 {
        break
      }
      body = body + chunk
    }
    // A short body means the client stalled (recv timeout) or disconnected:
    // reject instead of persisting a truncated line.
    if body.length() < request.content_length {
      http_respond(conn, 400, "{\"error\":\"truncated or oversized body\"}")
      return
    }
    if request.content_length == 0 && body.length() > 0 {
      // An HTTP/1.0-style upload without Content-Length: its body cannot be
      // framed, and silently treating it as empty dropped every line.
      http_respond(conn, 411, "{\"error\":\"length required\"}")
      return
    }
    // Drop bytes read past Content-Length (a pipelined next request); they
    // used to be ingested as part of this body.
    body = @core.slice(body, 0, request.content_length)
  }
  let is_get = request.verb == b"GET"
  let is_post = request.verb == b"POST"
  if is_get && request.path == b"/health" {
    http_respond(conn, 200, "{\"status\":\"ok\"}")
  } else if is_get && request.path == b"/stats" {
    // 6.2: with RBAC in force, stats are tenant-visible only with a valid
    // token (they expose store counters); open-local mode stays open.
    let has_rbac = @backend_native.file_exists(dir + "/RBAC")
    if has_rbac {
      let auth = @core.rbac_find(
        load_rbac_rules(dir),
        http_bearer_token(request.authorization),
      )
      if auth is None {
        http_respond(
          conn, 401, "{\"error\":\"missing or invalid bearer token\"}",
        )
        return
      }
      match auth {
        Some(r) =>
          match r.scope {
            Some(_) => {
              http_respond(
                conn, 403, "{\"error\":\"stats require an unscoped role\"}",
              )
              return
            }
            None => ()
          }
        None => ()
      }
    }
    run_locked(dir, false, () => {
      let log = open_log(dir)
      let payload = "{\"records\":" +
        log.count().to_string() +
        ",\"segments\":" +
        log.segment_count().to_string() +
        ",\"next_offset\":" +
        log.next_offset().to_string() +
        ",\"pending\":" +
        q.pending.to_string() +
        ",\"accepted\":" +
        q.accepted.to_string() +
        ",\"written\":" +
        q.written.to_string() +
        ",\"sampled_out\":" +
        q.sampled.to_string() +
        ",\"sampling\":" +
        sampling_stats_json(
          q.opts.sampling,
          q.accepted,
          q.written,
          q.sampled,
          q.sampled_rate,
        ) +
        ",\"duplicates\":" +
        q.duplicates.to_string() +
        ",\"ts_fallback\":" +
        q.ts_fallback.to_string() +
        ",\"backlog_alerts\":" +
        q.alerts.to_string() +
        ",\"pending_peak\":" +
        q.peak_pending.to_string() +
        ",\"pending_bytes\":" +
        q.pending_bytes.to_string() +
        ",\"rejected_requests\":" +
        q.rejected_requests.to_string() +
        ",\"rejected_lines\":" +
        q.rejected_lines.to_string() +
        ",\"drain_errors\":" +
        q.drain_errors.to_string() +
        "}"
      http_respond(conn, 200, payload)
      close_log(log)
    })
  } else if is_post && (request.path == b"/" || request.path == b"/push") {
    // 6.2: pushes are attributed to a tenant. With RBAC in force a valid
    // `Authorization: Bearer <token>` is mandatory and the role must carry
    // the `put` permission; open-local mode stays anonymous and is governed
    // by the `default` quota rule.
    let has_rbac = @backend_native.file_exists(dir + "/RBAC")
    let auth : @core.RbacRole? = if has_rbac {
      @core.rbac_find(
        load_rbac_rules(dir),
        http_bearer_token(request.authorization),
      )
    } else {
      None
    }
    let authed = match auth {
      Some(_) => true
      None => !has_rbac
    }
    if !authed {
      http_respond(conn, 401, "{\"error\":\"missing or invalid bearer token\"}")
      return
    }
    if has_rbac {
      match auth {
        Some(r) =>
          if !@core.rbac_allows(r, b"put") {
            http_respond(conn, 403, "{\"error\":\"role not allowed to write\"}")
            return
          }
        None => ()
      }
    }
    let role_name : Bytes = match auth {
      Some(r) => r.name
      None => b""
    }
    let (lines, _) = split_complete_lines(body, true)
    if lines.length() == 0 {
      // An empty (or blank-only) push is a client bug; answering 202 with
      // accepted=0 used to make a dropped payload look successful.
      http_respond(conn, 400, "{\"error\":\"empty body\"}")
      return
    }
    if lines.length() > 10000 {
      http_respond(conn, 400, "{\"error\":\"too many lines\"}")
      return
    }
    // 1.4 批次号: a batch is a duplicate only once every line of it has landed
    // (batch_ids) or is already queued (inflight). The id is confirmed on drain
    // success, not at admission: a crash between 202 and the drain must leave
    // it unconfirmed so the client's replay is re-ingested instead of skipped
    // (which lost the data outright). The key is namespaced by role so two
    // tenants may use the same client-side batch id.
    let batch_id_req = @utf8.decode_lossy(request.batch_id)
    if batch_id_req.length() > 0 && !valid_batch_id(batch_id_req) {
      http_respond(
        conn, 400, "{\"error\":\"invalid batch id (non-empty, <=256 bytes, no newline/tab)\"}",
      )
      return
    }
    let batch_key_req = batch_key(bytes_to_string(role_name), batch_id_req)
    if batch_key_req.length() > 0 {
      if q.batch_ids.get(batch_key_req) is Some(_) ||
        q.inflight.get(batch_key_req) is Some(_) {
        http_respond(
          conn,
          200,
          "{\"status\":\"duplicate-batch\",\"skipped\":" +
          lines.length().to_string() +
          "}",
        )
        return
      }
    }
    // 6.1 index isolation: reject the whole request when any line falls
    // outside the token role's data scope (the 202 contract stays intact).
    match auth {
      Some(r) =>
        match r.scope {
          Some(prefix) => {
            let mut denied : Bytes? = None
            for line in lines {
              let (k, _, _) = parse_ingest_line(line, q.opts)
              if !scope_allows_key(Some(prefix), k) {
                denied = Some(k)
                break
              }
            }
            match denied {
              Some(k) => {
                audit_log(
                  dir,
                  bytes_to_string(r.name),
                  "http",
                  "deny",
                  "scope:" + bytes_to_string(k),
                )
                http_respond(
                  conn, 403, "{\"error\":\"key outside role scope\"}",
                )
                return
              }
              None => ()
            }
          }
          None => ()
        }
      None => ()
    }
    // Source-side sampling runs before the queue, so the capacity below counts
    // only lines that will actually be written.
    let (kept, sampled_out, sampled_rate) = sampling_filter_lines(lines, q.opts)
    // 1.3: admit-time validation for failures the drain would otherwise hit
    // only after the 202 was already returned. An embedded tab/newline in the
    // dedup id is rejected here (400) instead of poisoning the queue and
    // killing the writer later.
    match q.opts.dedup_field_bytes {
      Some(_) =>
        for line in kept {
          let (_, _, fields) = parse_ingest_line(line, q.opts)
          match dedup_uid_from_fields(fields, q.opts) {
            Some(u) =>
              if !dedup_uid_ok(u) {
                http_respond(
                  conn, 400, "{\"error\":\"dedup id contains a tab/newline\"}",
                )
                return
              }
            None => ()
          }
        }
      None => ()
    }
    // A request larger than the whole queue can never be admitted, not even
    // when the queue is empty: tell the client to split it instead of letting
    // it retry the same 429 forever. The byte budget has the same shape: a
    // single request over --queue-bytes used to get 429 "backlog full" on an
    // empty queue, an unbreakable retry loop.
    let mut kept_bytes : Int64 = 0
    for line in kept {
      kept_bytes = kept_bytes + line.length().to_int64()
    }
    let over_lines = kept.length() > q.capacity
    let over_bytes = q.capacity_bytes > (0 : Int64) &&
      kept_bytes > q.capacity_bytes
    if over_lines || over_bytes {
      http_respond(
        conn,
        413,
        "{\"error\":\"request exceeds queue capacity\",\"lines\":" +
        kept.length().to_string() +
        ",\"capacity\":" +
        q.capacity.to_string() +
        (if q.capacity_bytes > (0 : Int64) {
          ",\"bytes\":" +
          kept_bytes.to_string() +
          ",\"capacity_bytes\":" +
          q.capacity_bytes.to_string()
        } else {
          ""
        }) +
        ",\"hint\":\"split into smaller batches\"}",
      )
      return
    }
    // 6.2 write/storage quota: pre-checked per request against the tenant's
    // rule and recorded when accepted (202), so a spent budget survives
    // restarts and a 202 always promises space under the storage share. The
    // drain path skips accounting (skip_quota).
    if kept.length() > 0 {
      let incoming : Int64 = kept_bytes
      let rule = @core.quota_for_role(q.quota_rules, role_name)
      match quota_write_error(dir, rule, incoming) {
        Some(_) => {
          // Not admitted, nothing buffered or accounted; the client can
          // retry after the window resets or the quota is raised.
          http_respond(
            conn, 429, "{\"error\":\"tenant write quota exceeded\",\"retry_after_ms\":1000}",
          )
          return
        }
        None => ()
      }
      if http_queue_enqueue(q, kept, incoming, batch_key_req) {
        quota_record_write(dir, rule, incoming)
        // Charge tenant storage by data-scope ownership: parse each kept
        // line's key (the drain re-parses anyway) and add the payload bytes
        // to every tenant scope the keys land in, matching the recalc pass.
        let charge : Array[(Bytes, Int64)] = []
        for line in kept {
          let (hk, hv, _) = parse_ingest_line(line, q.opts)
          charge.push((hk, (hk.length() + hv.length()).to_int64()))
        }
        quota_charge_storage_keys(dir, charge)
        q.accepted = q.accepted + kept.length().to_int64()
        q.sampled = q.sampled + sampled_out.to_int64()
        q.sampled_rate = q.sampled_rate + sampled_rate.to_int64()
        http_respond(
          conn,
          202,
          "{\"accepted\":" +
          kept.length().to_string() +
          ",\"sampled_out\":" +
          sampled_out.to_string() +
          ",\"pending\":" +
          q.pending.to_string() +
          "}",
        )
      } else {
        // Explicit backpressure: the request was not buffered, so the client
        // can retry the same payload — nothing is dropped silently.
        q.rejected_requests = q.rejected_requests + (1 : Int64)
        q.rejected_lines = q.rejected_lines + kept.length().to_int64()
        http_respond(
          conn,
          429,
          "{\"error\":\"backlog full\",\"pending\":" +
          q.pending.to_string() +
          ",\"retry_after_ms\":1000}",
        )
      }
    } else {
      q.sampled = q.sampled + sampled_out.to_int64()
      q.sampled_rate = q.sampled_rate + sampled_rate.to_int64()
      // The batch is fully resolved even when the sampler dropped every line:
      // confirm the key immediately so a retry is a no-op instead of
      // re-sampling (and re-counting) the same payload.
      if batch_key_req.length() > 0 {
        record_batch_id(dir, q.batch_ids, batch_key_req) catch {
          _ => ()
        }
      }
      http_respond(
        conn,
        202,
        "{\"accepted\":0,\"sampled_out\":" +
        sampled_out.to_string() +
        ",\"pending\":" +
        q.pending.to_string() +
        "}",
      )
    }
  } else {
    http_respond(conn, 404, "{\"error\":\"not found\"}")
  }
}

///|
/// Serve an HTTP push endpoint on 127.0.0.1:`port`: `POST /` (or `/push`) with
/// a body of log lines ingests them (same `--format`/`--key-field`/`--ts-field`
/// parsing as `ingest`), `GET /health` returns status, `GET /stats` returns
/// record/segment counts. Connections are handled serially; run until
/// interrupted.
fn cmd_http(
  dir : String,
  port : String?,
  queue_cap : String?,
  queue_bytes : String?,
  batch : String?,
  backlog_alert : String?,
  opts : IngestOptions,
) -> Unit raise @io.IoError {
  // M180: json/template push is the SDK-shaped payload (JSON Lines / parsed
  // template), reusing the exact ingest_lines pipeline of file ingest.
  if opts.format != "lines" &&
    opts.format != "kv" &&
    opts.format != "json" &&
    opts.format != "template" {
    raise @io.IoError::Invalid(
      "invalid format: " + opts.format + " (lines|kv|json|template)",
    )
  }
  let port_n = match port {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid port: " + s)
      }
    None => 8080
  }
  let queue_cap_n = match queue_cap {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid queue size: " + s)
      }
    None => 10000
  }
  let queue_bytes_n : Int64 = match queue_bytes {
    Some(s) =>
      @string.parse_int64(s) catch {
        _ => raise @io.IoError::Invalid("invalid queue bytes: " + s)
      }
    None => (0 : Int64)
  }
  let batch_n = match batch {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid batch: " + s)
      }
    None => 256
  }
  let backlog_alert_req = match backlog_alert {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid backlog alert: " + s)
      }
    None => {
      // M182: scale the default alert with the queue capacity. The old
      // absolute 5000 made small queues (--queue 50) never alert even when
      // full — the "积压告警" guarantee was unreachable for them. Explicit
      // --backlog-alert stays an absolute value.
      let half = queue_cap_n / 2
      if half < 1 {
        1
      } else {
        half
      }
    }
  }
  // A threshold at/above capacity can never be exceeded: clamp it so a full
  // queue still raises the backlog warning (1.3). `--queue 1` got threshold 1
  // from the default scaling and stayed silent even at peak 1.
  let backlog_alert_n = effective_backlog_threshold(
    backlog_alert_req, queue_cap_n,
  )
  if backlog_alert_n != backlog_alert_req && backlog_alert_req >= 0 {
    println(
      "WARN backlog alert " +
      backlog_alert_req.to_string() +
      " cannot trigger on a queue of " +
      queue_cap_n.to_string() +
      " lines; using " +
      backlog_alert_n.to_string() +
      " so a full queue still alerts",
    )
  }
  if queue_cap_n <= 0 ||
    batch_n <= 0 ||
    backlog_alert_req < 0 ||
    queue_bytes_n < (0 : Int64) {
    raise @io.IoError::Invalid(
      "queue and batch must be positive, backlog alert and queue bytes non-negative",
    )
  }
  let listen_fd = @backend_native.tcp_listen(port_n)
  if listen_fd < 0 {
    raise @io.IoError::Invalid(
      "cannot listen on 127.0.0.1:" +
      port_n.to_string() +
      " (code " +
      listen_fd.to_string() +
      ")",
    )
  }
  println(
    "moonlog http listening on http://127.0.0.1:" +
    port_n.to_string() +
    "  (POST / or /push, GET /health, GET /stats; queue " +
    queue_cap_n.to_string() +
    " lines, batch " +
    batch_n.to_string() +
    (if queue_bytes_n > (0 : Int64) {
      ", byte budget " + queue_bytes_n.to_string()
    } else {
      ""
    }) +
    ", backlog alert " +
    backlog_alert_n.to_string() +
    ")",
  )
  let dedup = match opts.dedup_field_bytes {
    Some(_) => Some(load_dedup_state(dir))
    None => None
  }
  let q : HttpQueue = {
    batch_ids: load_batch_ids(dir),
    inflight: @hashmap.HashMap::HashMap([]),
    lines: [],
    head: 0,
    pending: 0,
    capacity: queue_cap_n,
    batch: batch_n,
    alert_threshold: backlog_alert_n,
    alert_bytes: scaled_alert_bytes(queue_bytes_n, backlog_alert_n, queue_cap_n),
    alerts: 0,
    backlog_active: false,
    backlog_since: 0,
    peak_pending: 0,
    rejected_requests: 0,
    rejected_lines: 0,
    capacity_bytes: queue_bytes_n,
    pending_bytes: 0,
    accepted: 0,
    written: 0,
    sampled: 0,
    sampled_rate: 0,
    ts_fallback: 0,
    duplicates: 0,
    dedup,
    opts,
    quota_rules: load_quota_rules(dir),
    head_ts: 0,
    last_report: 0,
    drain_errors: 0,
    drain_alert_active: false,
  }
  @backend_native.install_shutdown_handler()
  let mut stopping = false
  while !stopping {
    // Drain at full speed while a backlog exists. Draining a single batch and
    // then waiting up to 200ms on accept caps recovery at batch/200ms (~1.3k
    // lines/s), so a burst would linger for seconds. Bound each round to one
    // full queue worth of batches so accept (and /health) is not starved.
    let drain_limit = q.capacity / q.batch + 1
    let mut drained = 0
    while q.pending > 0 && drained < drain_limit {
      if !http_queue_drain(q, dir) {
        break
      }
      drained = drained + 1
    }
    stopping = @backend_native.shutdown_requested()
    if !stopping {
      let conn = @backend_native.tcp_accept_timeout(listen_fd, 200)
      if conn >= 0 {
        // A per-request failure (lock-busy /stats, sidecar IO error, ...)
        // must not terminate the server: answer 500 and keep serving and
        // draining. Before this, a single failed request killed the writer
        // and dropped everything still in the acknowledged queue.
        handle_http_connection(dir, conn, q) catch {
          e =>
            http_respond(
              conn,
              500,
              "{\"error\":\"" + json_escape_str(io_error_text(e)) + "\"}",
            )
        }
        @backend_native.conn_close_graceful(conn)
      }
    }
  }
  // Graceful shutdown: write every buffered line before exiting, so nothing
  // accepted with 202 is lost. Bounded — a permanently failing disk must not
  // hang the stop forever — and an unpersisted remainder is reported and
  // exits non-zero instead of pretending the drain succeeded.
  let drain_deadline = now_ms() + 10000
  while q.pending > 0 && now_ms() < drain_deadline {
    if !http_queue_drain(q, dir) {
      @backend_native.sleep_ms(50)
    }
  }
  let unpersisted = q.pending
  // 6.4: final snapshot so selfmon sees the drained (pending=0) terminal
  // state instead of a stale pre-shutdown backlog.
  selfmon_report_http(dir, q)
  println(
    "moonlog http shut down (" +
    (if unpersisted > 0 {
      "UNPERSISTED " + unpersisted.to_string() + " lines, "
    } else {
      "backlog drained, "
    }) +
    q.accepted.to_string() +
    " accepted / " +
    q.written.to_string() +
    " written / " +
    q.sampled.to_string() +
    " sampled out (keep " +
    actual_sample_rate_pct(q.written, q.sampled).to_string() +
    "%, rate keep " +
    actual_rate_keep_pct(q.accepted, q.sampled_rate).to_string() +
    "%) / " +
    q.duplicates.to_string() +
    " duplicates, peak " +
    q.peak_pending.to_string() +
    " lines, " +
    q.rejected_requests.to_string() +
    " rejected / " +
    q.rejected_lines.to_string() +
    " lines, " +
    q.drain_errors.to_string() +
    " drain errors, " +
    q.alerts.to_string() +
    " backlog alerts total)",
  )
  if unpersisted > 0 {
    eprintln(
      "error: " +
      unpersisted.to_string() +
      " accepted lines could not be persisted (drain failed)",
    )
    @backend_native.exit_process(1)
  }
}

///|
/// Match `needle` inside `hay`, optionally folding ASCII case.
fn match_needle(hay : Bytes, needle : Bytes, ignore_case : Bool) -> Bool {
  if ignore_case {
    @core.bytes_contains_ci(hay, needle)
  } else {
    @core.bytes_contains(hay, needle)
  }
}

///|
/// Full-text search: stream records in offset order and print those whose key
/// and/or value contains `text`. The linear scan costs O(records) per query;
/// with `--inverted` the per-segment inverted index (built lazily on first
/// use, persisted as the `<base>.log.inv` sidecar) preselects candidates and
/// a record matches when any query token occurs as a full word in its key or
/// value (ASCII case-folded) — word-level semantics, unlike the substring
/// scan. `--field`
/// selects `both` (default), `key` or `value` (ignored with `--inverted`);
/// `--ignore-case` folds ASCII
/// case; `--limit` stops early; `--from`/`--to` bound the offset range;
/// `--wildcard` switches the linear path to wildcard semantics: `*` matches
/// any byte sequence, `?` exactly one byte (byte-level — CJK patterns work
/// with one `?` per UTF-8 byte); mutually exclusive with `--inverted`.
/// Query protection (4.6): search takes the same concurrency slot, timeout
/// and scan budget as `query` (segment-level checks plus every-512-record
/// sampling; `--timeout <ms>` overrides the env default), and stops at
/// `MOONLOG_MAX_RESULTS` (default 1000) when `--limit` is absent — the
/// summary says when the cap stopped the scan, and `--limit -1` removes it.
fn cmd_search(
  dir : String,
  text : String,
  field : String,
  ignore_case : Bool,
  limit : String?,
  from : String?,
  to : String?,
  inverted : Bool,
  wildcard : Bool,
  since : String?,
  until : String?,
  require_time : Bool,
  timeout : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  // An empty needle is a substring of everything — both paths would scan the
  // whole table and "match" every record, which is never what the user
  // meant. Refuse it instead of pretending it succeeded.
  if text.length() == 0 {
    raise @io.IoError::Invalid("search text must not be empty")
  }
  let scope = active_scope(dir)
  if inverted && wildcard {
    raise @io.IoError::Invalid(
      "--wildcard and --inverted are mutually exclusive",
    )
  }
  if field != "both" && field != "key" && field != "value" {
    raise @io.IoError::Invalid("invalid field: " + field + " (both|key|value)")
  }
  // Forced time range (4.3): resolve --since/--until or the default window
  // (with --until alone the window ends at that bound); --require-time rejects
  // only the no-bound form. `--from/--to` remain offset bounds.
  let (since_lo, until_hi) = resolve_time_window(
    "search", since, until, require_time, json,
  )
  let since_ts : Int64? = Some(since_lo)
  let until_ts : Int64? = Some(until_hi)
  let needle = @utf8.encode(text)
  // All inverted searches refine candidates by the original substring: the
  // token index proves every query token occurs (and prefixes match), but not
  // adjacency or order. CJK unigrams and spaced phrases now go through the
  // index like ASCII words instead of falling back to a full linear scan; an
  // empty candidate set still degrades to the linear path for old sidecars.
  let max_hits = parse_limit_cap(limit)
  // 4.6 query protection: search is a retrieval entry point too, so it takes
  // the same concurrency slot, timeout and scan budget as `query`. Without
  // this, a large `search` (linear or inverted) bypasses every guard.
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let timeout_val : Int64 = parse_timeout_ms(timeout)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: timeout_val,
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  if inverted {
    let toks = @segment.tokenize(@utf8.encode(text), 16)
    run_read_snapshot(dir, log => {
      let lo = match from {
        Some(s) => parse_offset(s)
        None => (0 : UInt64)
      }
      let hi = match to {
        Some(s) => parse_offset(s)
        None => log.next_offset()
      }
      let mut hits = 0
      let mut stop = false
      let mut truncated = false
      let mut abort_msg : String? = None
      for seg in log.segments {
        if stop {
          break
        }
        if abort_msg is Some(_) {
          break
        }
        qg.check(seg.size)
        // Terms half only: field columns are not needed by a keyword search.
        ensure_seg_inv(dir, seg, 2, active=seg.next_offset == log.next_offset())
        // Intersect the prefix postings of every query token (4.1): a record
        // containing the phrase must contain all tokens. Prefix matching keeps
        // `payment` → `payments`, and intersection keeps CJK `数据库` from
        // selecting every record that merely shares one common character.
        let cands : Array[UInt64] = []
        for idx in seg.inv_tokens_intersection_postings(toks) {
          let off = seg.base_offset + idx.to_uint64()
          if off >= lo && off < hi {
            cands.push(off)
          }
        }
        // Substring refinement over the candidates (same semantics as the
        // linear path): intersection only proves all tokens occur, not that
        // they are adjacent or correctly ordered, so every record is
        // confirmed against the original needle. With zero candidates the
        // index has nothing to offer (no such token at all) — fall back to a
        // linear scan, because the substring may still exist.
        if cands.length() == 0 {
          // Index has nothing for this segment (or an old sidecar): scan only
          // this segment's slice, not the whole [lo, hi) range. The old
          // global fallback re-printed every segment's hits and the sentinel
          // summary, duplicating both when another segment did use its index.
          let seg_lo = if seg.base_offset > lo { seg.base_offset } else { lo }
          let seg_hi = if seg.next_offset < hi { seg.next_offset } else { hi }
          log.for_each_while(seg_lo, seg_hi, rec => {
            if !scope_allows_key(scope, rec.key) {
              return true
            }
            let hit = if field == "key" {
              match_needle(rec.key, needle, ignore_case)
            } else if field == "value" {
              match_needle(rec.value, needle, ignore_case)
            } else {
              match_needle(rec.key, needle, ignore_case) ||
              match_needle(rec.value, needle, ignore_case)
            }
            let mut in_time = true
            match since_ts {
              Some(t) => if rec.timestamp < t { in_time = false }
              None => ()
            }
            match until_ts {
              Some(t) => if rec.timestamp > t { in_time = false }
              None => ()
            }
            if hit && in_time {
              if max_hits >= 0 && hits >= max_hits {
                truncated = true
                stop = true
                return false
              }
              if json {
                print_json_record(rec)
              } else {
                print_record(rec)
              }
              hits = hits + 1
            }
            true
          })
        } else {
          let mut seen_cands = 0
          for off in cands {
            seen_cands = seen_cands + 1
            if seen_cands % 512 == 0 {
              match qg.check_soft(0) {
                Some(m) => abort_msg = Some(m)
                None => ()
              }
            }
            if abort_msg is Some(_) {
              break
            }
            if max_hits >= 0 && hits >= max_hits {
              truncated = true
              stop = true
              break
            }
            let rec = log.get(off) catch { _ => None }
            match rec {
              Some(r) => {
                let mut in_time = true
                match since_ts {
                  Some(t) => if r.timestamp < t { in_time = false }
                  None => ()
                }
                match until_ts {
                  Some(t) => if r.timestamp > t { in_time = false }
                  None => ()
                }
                let hit = if field == "key" {
                  match_needle(r.key, needle, ignore_case)
                } else if field == "value" {
                  match_needle(r.value, needle, ignore_case)
                } else {
                  match_needle(r.key, needle, ignore_case) ||
                  match_needle(r.value, needle, ignore_case)
                }
                if hit && in_time && scope_allows_key(scope, r.key) {
                  if json {
                    print_json_record(r)
                  } else {
                    print_record(r)
                  }
                  hits = hits + 1
                }
              }
              None => ()
            }
          }
        }
      }
      match abort_msg {
        Some(m) => raise @io.IoError::Invalid(m)
        None => ()
      }
      if json {
        eprintln(matches_summary(hits, truncated, max_hits) + " (inverted)")
      } else {
        println(matches_summary(hits, truncated, max_hits) + " (inverted)")
      }
    })
    return
  }
  run_read_snapshot(dir, log => {
    let lo = match from {
      Some(s) => parse_offset(s)
      None => (0 : UInt64)
    }
    let hi = match to {
      Some(s) => parse_offset(s)
      None => log.next_offset()
    }
    let mut hits = 0
    let mut truncated = false
    let mut seen = 0
    let mut abort_msg : String? = None
    // Segment-level scan budget: account the [lo, hi) segments before the
    // stream starts, so an oversized query is rejected before doing work.
    for seg in log.segments {
      if seg.next_offset <= lo || seg.base_offset >= hi {
        continue
      }
      qg.check(seg.size)
    }
    log.for_each_while(lo, hi, rec => {
      seen = seen + 1
      // Record-granularity timeout sampling (4.6): segment-level checks alone
      // miss a runaway scan inside one huge segment.
      if seen % 512 == 0 {
        match qg.check_soft(0) {
          Some(m) => abort_msg = Some(m)
          None => ()
        }
      }
      if abort_msg is Some(_) {
        return false
      }
      if !scope_allows_key(scope, rec.key) {
        return true
      }
      let hit = if wildcard {
        if field == "key" {
          @core.wildcard_contains(rec.key, needle, ignore_case)
        } else if field == "value" {
          @core.wildcard_contains(rec.value, needle, ignore_case)
        } else {
          @core.wildcard_contains(rec.key, needle, ignore_case) ||
          @core.wildcard_contains(rec.value, needle, ignore_case)
        }
      } else if field == "key" {
        match_needle(rec.key, needle, ignore_case)
      } else if field == "value" {
        match_needle(rec.value, needle, ignore_case)
      } else {
        match_needle(rec.key, needle, ignore_case) ||
        match_needle(rec.value, needle, ignore_case)
      }
      let mut in_time = true
      match since_ts {
        Some(t) => if rec.timestamp < t { in_time = false }
        None => ()
      }
      match until_ts {
        Some(t) => if rec.timestamp > t { in_time = false }
        None => ()
      }
      if hit && in_time {
        if max_hits >= 0 && hits >= max_hits {
          truncated = true
          return false
        }
        if json {
          print_json_record(rec)
        } else {
          print_record(rec)
        }
        hits = hits + 1
      }
      true
    })
    match abort_msg {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    if json {
      eprintln(matches_summary(hits, truncated, max_hits))
    } else {
      println(matches_summary(hits, truncated, max_hits))
    }
  })
}

///|
/// Query timeout (4.6): a query whose per-segment guard notices the elapsed
/// time over this bound aborts with a diagnostic. Default 30s, 0 disables;
/// override with `MOONLOG_QUERY_TIMEOUT_MS` or per-query `--timeout`.
fn query_timeout_ms() -> Int64 raise @io.IoError {
  match @env.get_env_var("MOONLOG_QUERY_TIMEOUT_MS") {
    Some(v) => {
      let w : Int64 = @string.parse_int64(v) catch { _ => 30_000L }
      if w >= 0 {
        w
      } else {
        // A negative timeout used to be "disabled for free" — an operator
        // typo silently removed the circuit breaker from every entry, which
        // is the exact opposite of the env's purpose. Fail loudly; 0 keeps
        // its documented "disabled" meaning.
        raise @io.IoError::Invalid(
          "query timeout must be >= 0ms: " +
          w.to_string() +
          " (check MOONLOG_QUERY_TIMEOUT_MS)",
        )
      }
    }
    None => 30000L
  }
}

///|
/// Parse an explicit `--timeout` override shared by every guarded entry
/// (query/search/scan family/context): non-numeric fails as before, and a
/// negative value now fails too — it used to silently disable the breaker
/// (M130's "negative means disabled" was an accident of the comparison, not
/// a contract). 0 keeps its documented "disabled" meaning.
fn parse_timeout_ms(t : String?) -> Int64 raise @io.IoError {
  match t {
    Some(s) => {
      let v : Int64 = @string.parse_int64(s) catch {
        _ => raise @io.IoError::Invalid("invalid timeout: " + s)
      }
      if v >= 0 {
        v
      } else {
        raise @io.IoError::Invalid("timeout must be >= 0ms: " + v.to_string())
      }
    }
    None => query_timeout_ms()
  }
}

///|
/// Integer fast path for latency samples (5.1): the common shape is a plain
/// millisecond count (`latency=123`), and decoding it to a String just to
/// call parse_double allocated once per record on every aggregate pass. Up
/// to 15 digits (< 2^53) accumulates exactly in a Double, so the value is
/// bit-identical to parse_double for the same text; fractions, exponents and
/// unit suffixes fall through to the general parser.
fn parse_duration_int_bytes(raw : Bytes) -> Double? {
  let n = raw.length()
  if n == 0 || n > 15 {
    return None
  }
  let neg = raw.at(0).to_int() == 45
  let mut i = if neg { 1 } else { 0 }
  if i >= n {
    return None
  }
  let mut v : Double = 0.0
  while i < n {
    let c = raw.at(i).to_int()
    if c < 48 || c > 57 {
      return None
    }
    v = v * 10.0 + (c - 48).to_double()
    i = i + 1
  }
  if neg {
    Some(-v)
  } else {
    Some(v)
  }
}

///|
/// Parse a metric sample that may carry a trailing time unit — logfmt values
/// like `latency=42ms` and JSON string attributes like `{"latency":"1.2s"}`
/// are the production shapes, and a bare parse_double silently dropped every
/// one of them: the dashboard trend reported "no numeric samples" while the
/// error-rate columns of the very same panel stayed correct (5.5 sixth
/// round). Plain numbers keep their raw value (the dashboards have always
/// treated the field as milliseconds); a recognized unit suffix — ns, us,
/// µs (U+00B5), μs (U+03BC), ms, s — with optional surrounding whitespace
/// scales the number into milliseconds, so mixed unit spellings sample one
/// distribution instead of two. Unknown suffixes stay dropped: guessing a
/// dimension ("KB"? a bare "m" for minutes?) would poison the quantiles
/// worse than omitting the sample.
fn parse_duration_ms(s : String) -> Double? {
  let plain : Double? = Some(@string.parse_double(s)) catch { _ => None }
  match plain {
    Some(d) => Some(d)
    None => {
      let n = s.length()
      let mut end = n
      while end > 0 {
        let c = s[end - 1]
        if c == 32 || c == 9 || c == 10 || c == 13 {
          end = end - 1
        } else {
          break
        }
      }
      let mut unit = 0
      let mut cut = end
      if end >= 2 {
        let c1 = s[end - 2]
        let c0 = s[end - 1]
        if c1 == 0x6D && c0 == 0x73 {
          unit = 1
          cut = end - 2
        } else if (c1 == 0x75 || c1 == 0xB5 || c1 == 0x3BC) && c0 == 0x73 {
          unit = 2
          cut = end - 2
        } else if c1 == 0x6E && c0 == 0x73 {
          unit = 3
          cut = end - 2
        } else if c0 == 0x73 {
          unit = 4
          cut = end - 1
        }
      } else if end == 1 {
        if s[0] == 0x73 {
          unit = 4
          cut = 0
        }
      }
      if unit > 0 {
        let mut start = cut
        while start > 0 {
          let c = s[start - 1]
          if c == 32 || c == 9 || c == 10 || c == 13 {
            start = start - 1
          } else {
            break
          }
        }
        let mut head = 0
        while head < start {
          let c = s[head]
          if c == 32 || c == 9 || c == 10 || c == 13 {
            head = head + 1
          } else {
            break
          }
        }
        if head >= start {
          return None
        }
        let v : Double? = Some(
          @string.parse_double(s.substring(start=head, end=start)),
        ) catch {
          _ => None
        }
        match v {
          Some(d) =>
            // Divide for the sub-ms units: 950 * 0.001 drifts into
            // 0.9500000000000001 while 950 / 1000.0 rounds to exactly 0.95.
            Some(
              if unit == 1 {
                d
              } else if unit == 2 {
                d / 1000.0
              } else if unit == 3 {
                d / 1000000.0
              } else {
                d * 1000.0
              },
            )
          None => None
        }
      } else {
        None
      }
    }
  }
}

///|
/// Max concurrent queries per directory (4.6): enforced with flock slots on
/// `<dir>/QLOCK.<i>`; a query that cannot get a slot within the lock timeout
/// is rejected. Default 4; override with `MOONLOG_MAX_CONCURRENT_QUERIES`.
fn max_concurrent_queries() -> Int32 raise @io.IoError {
  match @env.get_env_var("MOONLOG_MAX_CONCURRENT_QUERIES") {
    Some(v) => {
      let w : Int32 = @string.parse_int(v) catch { _ => 4 }
      if w >= 0 {
        w
      } else {
        // A negative slot count turned acquire_query_slot into a 5s wait
        // that always ended in the absurd "too many concurrent queries
        // (limit -2)". Fail loudly; 0 keeps its meaning as "no query may
        // run" (immediate rejection).
        raise @io.IoError::Invalid(
          "max concurrent queries must be >= 0: " +
          w.to_string() +
          " (check MOONLOG_MAX_CONCURRENT_QUERIES)",
        )
      }
    }
    None => 4
  }
}

///|
/// Scan budget (4.6): a query whose pushed-down scan set exceeds this many
/// bytes aborts before doing the work. Default 512MB, 0 disables; override
/// with `MOONLOG_MAX_SCAN_BYTES`.
fn max_scan_bytes() -> Int64 raise @io.IoError {
  match @env.get_env_var("MOONLOG_MAX_SCAN_BYTES") {
    Some(v) => {
      let w : Int64 = @string.parse_int64(v) catch { _ => 536870912 }
      if w >= 0 {
        w
      } else {
        // A negative budget made the guard skip every check instead of
        // tripping it — the breaker silently disappeared. Fail loudly; 0
        // keeps its documented "disabled" meaning.
        raise @io.IoError::Invalid(
          "scan budget must be >= 0 bytes: " +
          w.to_string() +
          " (check MOONLOG_MAX_SCAN_BYTES)",
        )
      }
    }
    None => 536870912
  }
}

///|
/// Default result-set cap (4.6): `query` and `search` stop after this many
/// matches when no `--limit` is given, so a forgotten limit cannot dump an
/// unbounded result set. `--limit -1` (or `MOONLOG_MAX_RESULTS=0`) removes
/// the cap. Default 1000. A malformed value used to fall back to 1000 and a
/// negative one silently removed the cap entirely — a typo quietly disarmed
/// the result-set breaker, the same failure the timeout/budget/slot knobs
/// already refuse. Both now fail loudly naming the env; 0 keeps its
/// documented "disabled" meaning.
fn default_max_results() -> Int32 raise @io.IoError {
  match @env.get_env_var("MOONLOG_MAX_RESULTS") {
    Some(v) => {
      let n : Int32 = @string.parse_int(v) catch {
        _ => raise @io.IoError::Invalid("invalid MOONLOG_MAX_RESULTS: " + v)
      }
      if n < 0 {
        raise @io.IoError::Invalid(
          "MOONLOG_MAX_RESULTS must be >= 0 (0 removes the cap): " +
          n.to_string(),
        )
      }
      if n == 0 {
        -1
      } else {
        n
      }
    }
    None => 1000
  }
}

///|
/// Resolve `--limit` (4.6): an explicit value, or the env default. `-1` is
/// the documented "no cap" form; anything below it used to reach the same
/// state as -1, so a mistyped `--limit -2` silently removed the result-set
/// cap. It now fails like the other 4.6 breakers.
fn parse_limit_cap(opt : String?) -> Int32 raise @io.IoError {
  match opt {
    Some(s) => {
      let n : Int32 = @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid limit: " + s)
      }
      if n < -1 {
        raise @io.IoError::Invalid(
          "limit must be >= -1 (-1 removes the cap): " + n.to_string(),
        )
      }
      n
    }
    None => default_max_results()
  }
}

///|
/// Closing line for a query result set: counts matches and, when the cap
/// stopped the scan, makes the truncation explicit so callers can retry with
/// `--limit -1` (or a higher `MOONLOG_MAX_RESULTS`).
fn matches_summary(hits : Int32, truncated : Bool, max_hits : Int32) -> String {
  if truncated {
    "(" +
    hits.to_string() +
    " matches, stopped at limit " +
    max_hits.to_string() +
    " (pass --limit -1 for all))"
  } else {
    "(" + hits.to_string() + " matches)"
  }
}

///|
/// Acquire one query-concurrency slot (4.6), retrying on a small interval
/// for up to the lock timeout before rejecting the query. The slot is held
/// until the process exits (CLI queries are short-lived).
fn acquire_query_slot(dir : String) -> Unit raise @io.IoError {
  let max = max_concurrent_queries()
  // 0 means "no query may run"; waiting the full lock timeout for a slot
  // that can never appear only turns a configuration error into a 5s hang
  // per query. Reject at admission.
  if max == 0 {
    raise @io.IoError::Invalid(
      "too many concurrent queries (limit 0); queries are disabled by MOONLOG_MAX_CONCURRENT_QUERIES=0",
    )
  }
  let deadline = now_ms() + lock_timeout_ms().to_int64()
  let mut idx : Int32 = 0
  while true {
    let fd = @backend_native.try_query_slot(dir, idx)
    if fd >= 0 {
      // Held on purpose for the rest of this process; no explicit release.
      return
    }
    idx = idx + 1
    if idx >= max {
      if now_ms() >= deadline {
        raise @io.IoError::Invalid(
          "too many concurrent queries (limit " +
          max.to_string() +
          "); wait for one to finish or raise MOONLOG_MAX_CONCURRENT_QUERIES",
        )
      }
      idx = 0
      @backend_native.sleep_ms(20)
    }
  }
}

///|
/// Per-query guard (4.6): accumulates the pushed-down scan set and aborts
/// the query when the timeout or the scan budget is exceeded — one runaway
/// query cannot hold the store.
struct QueryGuard {
  t0 : Int64
  timeout : Int64
  budget : Int64
  mut scanned : Int64
  mut segs : Int32
}

///|
/// Account one segment (or 0 bytes for an in-segment sampling tick) and
/// return the violation message when the timeout or scan budget is exceeded
/// (0 disables either). Non-raising so record-level callbacks can call it.
fn QueryGuard::check_soft(self : QueryGuard, seg_size : Int64) -> String? {
  self.segs = self.segs + 1
  self.scanned = self.scanned + seg_size
  let elapsed = now_ms() - self.t0
  if self.timeout > 0 && elapsed > self.timeout {
    return Some(
      "query timeout after " +
      elapsed.to_string() +
      " ms (" +
      self.segs.to_string() +
      " segments, " +
      self.scanned.to_string() +
      " bytes scanned); narrow the time range or raise MOONLOG_QUERY_TIMEOUT_MS",
    )
  }
  if self.budget > 0 && self.scanned > self.budget {
    return Some(
      "scan budget exceeded: " +
      self.scanned.to_string() +
      " bytes > " +
      self.budget.to_string() +
      " (narrow the time range or raise MOONLOG_MAX_SCAN_BYTES)",
    )
  }
  None
}

///|
/// Account one segment and raise on violation (for non-callback contexts).
fn QueryGuard::check(
  self : QueryGuard,
  seg_size : Int64,
) -> Unit raise @io.IoError {
  match self.check_soft(seg_size) {
    Some(m) => raise @io.IoError::Invalid(m)
    None => ()
  }
}

///|
/// Shared 4.6 entry for the streamed scan-family commands: concurrency slot,
/// tenant quota (6.2), timeout parsing and the QueryGuard itself. Scans
/// cannot account segments up front the way search does (the time pushdown
/// inside `for_each_time_range` skips segments invisibly to the caller), so
/// the budget is fed from decoded record bytes via `ScanGuard::tick`.
fn scan_query_guard(
  dir : String,
  timeout : String?,
) -> QueryGuard raise @io.IoError {
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let timeout_val : Int64 = parse_timeout_ms(timeout)
  {
    t0: now_ms(),
    timeout: timeout_val,
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
}

///|
/// Callback guard for streamed scans (4.6): record-granularity timeout
/// sampling plus a decoded-bytes scan budget, usable inside the non-raising
/// `for_each_while`/`for_each_time_range` callbacks (check_soft pattern).
/// `tick` returns false when the scan must stop; the caller raises
/// `abort` after the loop.
struct ScanGuard {
  qg : QueryGuard
  mut seen : Int32
  mut win_bytes : Int64
  mut abort : String?
}

///|
fn ScanGuard::tick(self : ScanGuard, key_len : Int32, val_len : Int32) -> Bool {
  self.seen = self.seen + 1
  self.win_bytes = self.win_bytes + key_len.to_int64() + val_len.to_int64()
  // Budget at record granularity, timeout every 512 records: a single huge
  // record can already exceed the scan budget, and waiting for the next
  // sampling tick decoded 511 more of them past the breaker. Check the
  // in-window bytes against the remaining budget on every record (cheap
  // integer math), and only pay for the clock read on the sampling tick.
  let over_budget = self.qg.budget > 0 &&
    self.qg.scanned + self.win_bytes > self.qg.budget
  if over_budget || self.seen % 512 == 0 {
    match self.qg.check_soft(self.win_bytes) {
      Some(m) => self.abort = Some(m)
      None => ()
    }
    self.win_bytes = 0
  }
  !(self.abort is Some(_))
}

///|
/// Raise the recorded violation of a streamed scan (after the loop).
fn ScanGuard::raise_if_aborted(self : ScanGuard) -> Unit raise @io.IoError {
  match self.abort {
    Some(m) => raise @io.IoError::Invalid(m)
    None => ()
  }
}

///|
/// Default query time window (4.3): scans without an explicit `--since` are
/// scoped to the last this-many milliseconds (24h), so a forgotten time
/// bound cannot trigger an unbounded scan. Override with
/// `MOONLOG_QUERY_WINDOW_MS`. A zero or negative override makes every
/// default-windowed query silently return zero records behind an absurd
/// INFO note ("scoped to the last -5s") — a broken env value must fail
/// loudly (4.3 fourth round), not quietly empty every result the operator
/// looks at.
fn query_window_ms() -> Int64 raise @io.IoError {
  match @env.get_env_var("MOONLOG_QUERY_WINDOW_MS") {
    Some(v) => {
      let w : Int64 = @string.parse_int64(v) catch { _ => 86_400_000 }
      if w >= 1 {
        w
      } else {
        raise @io.IoError::Invalid(
          "query window must be >= 1ms: " +
          w.to_string() +
          " (check MOONLOG_QUERY_WINDOW_MS)",
        )
      }
    }
    None => 86_400_000
  }
}

///|
/// Resolve a retrieval command's effective time window (4.3): explicit
/// `--since`/`--until`, or the default window. When only `--until` is given,
/// the default window ends at that bound rather than at wall-clock now — a
/// historical `--until 2000` used to produce an inverted window (error) in
/// query/aggregate/cluster and a silent `(0 matches)` in search/trend. With
/// `--require-time`, either bound is enough to avoid an unbounded scan; only
/// supplying neither is rejected. `--since 0` remains the explicit
/// full-history escape hatch.
fn resolve_time_window(
  cmd : String,
  since : String?,
  until : String?,
  require_time : Bool,
  json : Bool,
) -> (Int64, Int64) raise @io.IoError {
  let has_until = match until {
    Some(_) => true
    None => false
  }
  let until_ts : Int64 = match until {
    Some(s) => parse_ts_arg("until", s)
    None => TS_MAX
  }
  let since_ts : Int64 = match since {
    Some(s) => parse_ts_arg("since", s)
    None => {
      if require_time && !has_until {
        raise @io.IoError::Invalid(
          cmd +
          " requires --since or --until (unbounded scans are disabled by --require-time); pass --since 0 to scan everything explicitly",
        )
      }
      let win = query_window_ms()
      if !json {
        if has_until {
          println(
            "INFO " +
            cmd +
            " scoped to the last " +
            (win / (1000 : Int64)).to_string() +
            "s ending at --until (pass --since to override, --since 0 for everything)",
          )
        } else {
          println(
            "INFO " +
            cmd +
            " scoped to the last " +
            (win / (1000 : Int64)).to_string() +
            "s (default window; pass --since to override, --since 0 for everything)",
          )
        }
      }
      if has_until {
        until_ts - win
      } else {
        now_ms() - win
      }
    }
  }
  assert_time_window(cmd, since_ts, until_ts)
  (since_ts, until_ts)
}

///|
/// Reject an inverted event-time window (4.3 fourth round): `--since` after
/// `--until` mathematically scans the empty set, which every entry point
/// reported as a plain "(0 matches)" — a swapped or mistyped argument
/// silently emptied the result instead of failing. `lo == hi` stays legal
/// (the half-open window is then empty by construction).
fn assert_time_window(
  cmd : String,
  lo : Int64,
  hi : Int64,
) -> Unit raise @io.IoError {
  if lo > hi {
    raise @io.IoError::Invalid(
      cmd +
      ": inverted time window — --since " +
      lo.to_string() +
      " is after --until " +
      hi.to_string(),
    )
  }
}

///|
/// Sentinel upper bound meaning "no --until given".
const TS_MAX : Int64 = 9223372036854775807L

///|
/// Parse a command-line timestamp argument (M216): a plain integer is epoch
/// milliseconds (the historical format), anything else falls back to the
/// 2.3 ISO-8601 parser (`2026-11-12T08:02:00Z`, bare dates, offsets, comma
/// fractions) so a time window can be given in the same format the records
/// display. `word` names the option in the error ("since"/"until").
fn parse_ts_arg(word : String, s : String) -> Int64 raise @io.IoError {
  let n = @string.parse_int64(s) catch { _ => -1L }
  if n >= 0 {
    n
  } else {
    let ms = @core.parse_iso8601_ms(@utf8.encode(s), -1L)
    if ms < 0 {
      raise @io.IoError::Invalid("invalid " + word + ": " + s)
    }
    ms
  }
}

///|
/// Parse a `--clock-skew` argument: a plain integer is milliseconds (the
/// historical form), otherwise `±N<unit>` with a lowercase unit of `ms` /
/// `s` / `m` / `h` — `-5s`, `+500ms`, `2m`, `-1h`. A skew is a correction
/// span, not a point in time, so ISO-8601 does not apply; uppercase `M` is
/// deliberately not a unit (month confusion), and a magnitude past ten
/// digits cannot be a clock offset.
fn parse_skew_ms(s : String) -> Int64 raise @io.IoError {
  let b = @utf8.encode(s)
  let len = b.length()
  if len > 0 {
    let last = b.at(len - 1).to_int()
    let is_letter = (last >= 65 && last <= 90) || (last >= 97 && last <= 122)
    if is_letter {
      let mut i = 0
      let sign : Int64 = if b.at(0).to_int() == 45 {
        i = 1
        -1L
      } else if b.at(0).to_int() == 43 {
        i = 1
        1L
      } else {
        1L
      }
      let mut value : Int64 = 0
      let mut digits = 0
      while i < len && b.at(i).to_int() >= 48 && b.at(i).to_int() <= 57 {
        value = value * 10L + (b.at(i).to_int() - 48).to_int64()
        i = i + 1
        digits = digits + 1
        if digits > 10 {
          raise @io.IoError::Invalid("invalid clock skew: " + s)
        }
      }
      if digits == 0 {
        raise @io.IoError::Invalid("invalid clock skew: " + s)
      }
      let mult : Int64 = if i + 2 == len &&
        b.at(i).to_int() == 109 &&
        b.at(i + 1).to_int() == 115 {
        1L
      } else if i + 1 == len {
        match b.at(i).to_int() {
          109 => 60000L
          115 => 1000L
          104 => 3600000L
          _ => raise @io.IoError::Invalid("invalid clock skew: " + s)
        }
      } else {
        raise @io.IoError::Invalid("invalid clock skew: " + s)
      }
      return sign * value * mult
    }
  }
  @string.parse_int64(s) catch {
    _ => raise @io.IoError::Invalid("invalid clock skew: " + s)
  }
}

///|
/// Whether a record timestamp passes the half-open `[lo, hi)` epoch-ms bounds
/// of the 4.3 forced time range. `lo <= 0` and `hi >= TS_MAX` mean unbounded.
fn scan_ts_allows(rec_ts : Int64, lo_ts : Int64, hi_ts : Int64) -> Bool {
  (lo_ts <= 0 || rec_ts >= lo_ts) && (hi_ts >= TS_MAX || rec_ts < hi_ts)
}

///|
/// 4.3 forced time range tri-state shared by the scan-family and
/// export-jsonl: without an explicit `--since` the command degrades to the
/// default window (last 24h, `MOONLOG_QUERY_WINDOW_MS`) instead of scanning
/// unbounded; with `--require-time` such a scan is rejected outright;
/// `--since 0` is an explicit full-history scan and bypasses both. Returns
/// the half-open `[lo, hi)` epoch-ms bounds (`lo=0`/`hi=TS_MAX` = unbounded).
/// With `json` the default-window INFO note is suppressed so a machine
/// readable stdout stays clean.
fn scan_time_bounds(
  cmd : String,
  since : String?,
  until : String?,
  require_time : Bool,
  json : Bool,
) -> (Int64, Int64) raise @io.IoError {
  resolve_time_window(cmd, since, until, require_time, json)
}

///|
/// Unified-schema query: stream records in offset order and keep those that
/// match every given condition (AND). `--service` matches the record key
/// (schema ingest stores the service name as the key) or a parsed service
/// field; `--level`, `--host` and `--trace-id` match parsed fields;
/// `--contains` matches the raw value as an ASCII case-insensitive substring;
/// `--level-min`/`--level-max` filter by severity rank (debug<info<warn<
/// error<fatal; a range filter requires a known level — unknown levels are
/// excluded); `--since`/`--until` bound
/// the record timestamp (epoch ms, inclusive). Pushdown (4.2): time bounds
/// skip whole segments via `min_ts`/`max_ts` without decoding, and with
/// `--indexed` the equality/range conditions expand to field-column postings
/// preselection before the full AND refinement.
/// Forced time range (4.3): a query without either bound degrades to the
/// default window (last 24h, `MOONLOG_QUERY_WINDOW_MS`) instead of scanning
/// unbounded; with `--until` alone that window ends at the bound; with
/// `--require-time` supplying neither bound is rejected outright. `--since 0`
/// is an explicit full scan and bypasses both.
/// `--limit` stops early; without it the result set is capped at
/// `MOONLOG_MAX_RESULTS` (default 1000, `--limit -1` removes the cap) and
/// the summary marks the truncation. With `--sort-by-time`, matches are
/// collected and
/// printed ordered by event time (ties keep offset order) instead of the
/// arrival (offset) order — the standard answer to out-of-order delivery.
/// With `--indexed`, **every** equality/range condition is pushed down: each
/// expands to per-segment field-column postings (`name=value`, service also
/// via the record key), the posting unions are intersected, and a record must
/// appear in every pushed condition before the full AND refinement — the
/// candidate set itself is the combination, not just the shortest list.
/// `--explain` prints the pushed conditions, candidate count and
/// skipped-segment count so the storage-level execution can be audited. No
/// condition falls back to the linear scan. Output is the standard record
/// line, or JSON with `--json`. Non-schema records still match `--service`
/// via the key and `--contains` via the value, so mixed directories stay
/// queryable.
fn cmd_query(
  dir : String,
  level : String?,
  service : String?,
  host : String?,
  trace_id : String?,
  level_min : String?,
  level_max : String?,
  contains : String?,
  since : String?,
  until : String?,
  limit : String?,
  indexed : Bool,
  sort_by_time : Bool,
  field_filter : (String, String)?,
  json : Bool,
  require_time : Bool,
  timeout : String?,
  explain : Bool,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  let level_b : Bytes? = match level {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let service_b : Bytes? = match service {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let host_b : Bytes? = match host {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let trace_b : Bytes? = match trace_id {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let field_ff : (Bytes, Bytes)? = match field_filter {
    Some(f) => Some((@utf8.encode(f.0), @utf8.encode(f.1)))
    None => None
  }
  let contains_b : Bytes? = match contains {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  // 4.3 forced time range: explicit bounds, or the default window (ending at
  // --until when only that is supplied); --require-time rejects only the
  // no-bound form. `--since 0` is explicit and scans everything.
  let (since_lo, until_hi) = resolve_time_window(
    "query", since, until, require_time, json,
  )
  let since_ts : Int64? = Some(since_lo)
  let until_ts : Int64? = Some(until_hi)
  // 4.6 query guard: concurrency slot, per-segment timeout and scan budget.
  acquire_query_slot(dir)
  // 6.2 tenant concurrency quota, shared with every analysis entry point.
  acquire_tenant_query_quota(dir)
  let timeout_val : Int64 = parse_timeout_ms(timeout)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: timeout_val,
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  let min_rank : Int32? = match level_min {
    Some(s) => {
      let r = @core.level_rank(@utf8.encode(s))
      if r < 0 {
        raise @io.IoError::Invalid("invalid level: " + s)
      }
      Some(r)
    }
    None => None
  }
  let max_rank : Int32? = match level_max {
    Some(s) => {
      let r = @core.level_rank(@utf8.encode(s))
      if r < 0 {
        raise @io.IoError::Invalid("invalid level: " + s)
      }
      Some(r)
    }
    None => None
  }
  let max_hits = parse_limit_cap(limit)
  // --indexed: every equality/range condition (including a level-rank range
  // expanded over the five known levels) expands to field-column postings;
  // their intersection preselects candidates before the full AND refinement.
  let has_level_cond = match level_b {
    Some(_) => true
    None =>
      match min_rank {
        Some(_) => true
        None =>
          match max_rank {
            Some(_) => true
            None => false
          }
      }
  }
  let level_values : Array[Bytes]? = if has_level_cond {
    let vals : Array[Bytes] = []
    let lo_r : Int32 = match min_rank {
      Some(r) => r
      None => 0
    }
    let hi_r : Int32 = match max_rank {
      Some(r) => r
      None => 4
    }
    // Equal-level filters enumerate the rank's whole shape set too: the
    // linear path matches through `level_rank` (so `--level 17`, `--level
    // error` and `--level ERROR` all agree), and the pushdown must probe the
    // same shape set or it would miss the numeric form stored in the field
    // column (4.2 third round).
    let lo_e : Int32 = match level_b {
      Some(l) => @core.level_rank(follow_lower_ascii(l))
      None => lo_r
    }
    let hi_e : Int32 = match level_b {
      Some(l) => @core.level_rank(follow_lower_ascii(l))
      None => hi_r
    }
    let table : Array[(Int32, Bytes)] = [
      (0, b"debug"),
      (1, b"info"),
      (2, b"warn"),
      (3, b"error"),
      (4, b"fatal"),
    ]
    // Numeric OTel severity bands per rank (M190): `severity_number=17`
    // stores `level=17` in the field column, not `level=error`.
    let digits : Array[Array[Bytes]] = [
      [b"1", b"2", b"3", b"4", b"5", b"6", b"7", b"8"],
      [b"9", b"10", b"11", b"12"],
      [b"13", b"14", b"15", b"16"],
      [b"17", b"18", b"19", b"20"],
      [b"21", b"22", b"23", b"24"],
    ]
    for pair in table {
      let (r, v) = pair
      if r >= lo_e && r <= hi_e {
        // Case-insensitive equality (3.2): field columns store lowercase
        // values, so `--level ERROR` must fold to the table's `error`.
        vals.push(v)
        for dv in digits[r] {
          vals.push(dv)
        }
      }
    }
    Some(vals)
  } else {
    None
  }
  // Filter names are an array too: a non-canonical `--where` name must probe
  // its case variants (`Latency` vs `latency` — the column keeps the literal
  // name while the linear refinement matches case-insensitively), and any
  // one of the names matching is enough (OR over names, AND over filters).
  let idx_filters : Array[(Array[Bytes], Array[Bytes], Bool)] = []
  if indexed {
    // 3.2: field columns store canonical names with ASCII-lowercase values
    // (aliases squashed to the 2.2 slots, JSON records flattened), so
    // pushdown probes lowercase values. The raw value is probed too for
    // `service`, whose `__key__=` column keeps the original key case.
    match level_values {
      Some(vals) => idx_filters.push(([b"level"], vals, false))
      None => ()
    }
    match service_b {
      Some(s) => {
        let s_l = follow_lower_ascii(s)
        let vals : Array[Bytes] = if s_l == s { [s] } else { [s_l, s] }
        idx_filters.push(([b"service"], vals, true))
      }
      None => ()
    }
    match host_b {
      Some(h) => idx_filters.push(([b"host"], [follow_lower_ascii(h)], false))
      None => ()
    }
    match trace_b {
      Some(t) =>
        idx_filters.push(([b"trace_id"], [follow_lower_ascii(t)], false))
      None => ()
    }
    // Custom field filter (4.2 third round): field columns hold arbitrary
    // `name=value` pairs, so the condition pushes down like the built-in
    // ones. Alias names resolve to their canonical column (`severity_number`
    // probes `level`); values probe both spellings since non-canonical
    // fields keep their literal case in the column. A non-canonical NAME
    // keeps its literal case there too, so the probe set carries both
    // spellings of the name (4.2 fourth round) — the linear refinement
    // matches names case-insensitively, and without the variant the pushdown
    // would empty the candidate set and skip a segment the plain query
    // searches fine.
    match field_ff {
      Some(ff) => {
        let slot = @core.canonical_field(ff.0)
        let fname = if slot == 1 {
          [b"level"]
        } else if slot == 2 {
          [b"service"]
        } else if slot == 3 {
          [b"host"]
        } else if slot == 4 {
          [b"trace_id"]
        } else if slot == 5 {
          [b"message"]
        } else {
          let f_l = follow_lower_ascii(ff.0)
          if f_l == ff.0 {
            [ff.0]
          } else {
            [ff.0, f_l]
          }
        }
        let v_l = follow_lower_ascii(ff.1)
        let vals2 : Array[Bytes] = if v_l == ff.1 {
          [ff.1]
        } else {
          [v_l, ff.1]
        }
        idx_filters.push((fname, vals2, false))
      }
      None => ()
    }
  }
  let mut pushed : String = ""
  for f in idx_filters {
    if pushed.length() > 0 {
      pushed = pushed + ","
    }
    // The explain line names one probe per filter (the first of the case
    // variants for a non-canonical --where name) — the audit contract is
    // "which conditions pushed down", not every spelling probed.
    pushed = pushed +
      (if f.0.length() > 0 {
        @utf8.decode(f.0[0]) catch {
          _ => ""
        }
      } else {
        ""
      })
  }
  if idx_filters.length() > 0 {
    run_read_snapshot(dir, log => {
      let mut hits = 0
      let mut stop = false
      let mut truncated = false
      let mut abort_msg : String? = None
      let mut total_cands : Int64 = 0
      let mut skipped : Int32 = 0
      for seg in log.segments {
        if stop {
          break
        }
        if abort_msg is Some(_) {
          break
        }
        // Pushdown (4.2): skip segments disjoint from the time bounds.
        let mut in_range = true
        if seg.record_count > 0 {
          match since_ts {
            Some(t) => if seg.max_ts < t { in_range = false }
            None => ()
          }
          match until_ts {
            Some(t) => if seg.min_ts > t { in_range = false }
            None => ()
          }
        }
        if !in_range {
          skipped = skipped + 1
          continue
        }
        qg.check(seg.size)
        // Fields half only: `--indexed` probes field columns, not terms.
        ensure_seg_inv(dir, seg, 1, active=seg.next_offset == log.next_offset())
        // All AND conditions are pushed down into the segment's field-column
        // index: each filter unions its name/case/value variants (service also
        // the __key__ column), and the helper returns only records present in
        // every filter. The candidate set is the storage-layer combination,
        // not just the shortest posting; the schema refinement below then
        // confirms the parsed shapes.
        let ix_cands = seg.inv_fields_intersection_postings(idx_filters)
        if ix_cands.length() == 0 {
          skipped = skipped + 1
          continue
        }
        let cands : Array[UInt64] = []
        for i2 in ix_cands {
          cands.push(seg.base_offset + i2.to_uint64())
        }
        total_cands = total_cands + cands.length().to_int64()
        let mut seen_cands : Int32 = 0
        for off in cands {
          seen_cands = seen_cands + 1
          // Record-granularity timeout sampling (4.6).
          if seen_cands % 512 == 0 {
            match qg.check_soft(0) {
              Some(m) => abort_msg = Some(m)
              None => ()
            }
          }
          if abort_msg is Some(_) {
            break
          }
          if max_hits >= 0 && hits >= max_hits {
            truncated = true
            stop = true
            break
          }
          let rec = log.get(off) catch { _ => None }
          match rec {
            Some(r) => {
              let mut hit = true
              match since_ts {
                Some(t) => if r.timestamp < t { hit = false }
                None => ()
              }
              match until_ts {
                Some(t) => if r.timestamp > t { hit = false }
                None => ()
              }
              if hit {
                // `--contains` is a raw substring of the stored value, so it
                // can reject a record before the expensive JSON/kv field
                // flattening. Without this every scan parsed 200k values and
                // a keyword filter took seconds; only the few candidates that
                // actually contain the needle now reach schema_matches.
                match contains_b {
                  Some(c) =>
                    if !@core.bytes_contains_ci(r.value, c) {
                      hit = false
                    }
                  None => ()
                }
              }
              if hit {
                // ctx_value_fields also flattens JSON values (2.1), so
                // unified-schema filtering and range levels cover SDK-style
                // JSON records (severity_text/service.name/...), not just
                // `name=value` storage.
                let fields = ctx_value_fields(r.value)
                let mut lv : Bytes? = None
                for pair in fields {
                  if @core.canonical_field(pair.0) == 1 {
                    lv = Some(pair.1)
                  }
                }
                let lr = match lv {
                  Some(l) => @core.level_rank(follow_lower_ascii(l))
                  None => -1
                }
                let ranged = match min_rank {
                  Some(_) => true
                  None =>
                    match max_rank {
                      Some(_) => true
                      None => false
                    }
                }
                if ranged {
                  // Consistent with the linear path: a range filter
                  // requires a known level.
                  if lr < 0 {
                    hit = false
                  } else {
                    match min_rank {
                      Some(rk) => if lr < rk { hit = false }
                      None => ()
                    }
                    match max_rank {
                      Some(rk) => if lr > rk { hit = false }
                      None => ()
                    }
                  }
                }
                if hit {
                  hit = @core.schema_matches(
                    fields,
                    r.key,
                    r.value,
                    level_b,
                    service_b,
                    host_b,
                    trace_b,
                    contains_b,
                  )
                  // Custom `--where` refinement (4.2 third round): the
                  // pushdown probed the field column, the refinement confirms
                  // the parsed field set.
                  if hit {
                    match field_ff {
                      Some(ff) =>
                        if !field_filter_match(fields, ff) {
                          hit = false
                        }
                      None => ()
                    }
                  }
                }
              }
              if hit && scope_allows_key(scope, r.key) {
                if json {
                  print_json_record(r)
                } else {
                  print_record(r)
                }
                hits = hits + 1
              }
            }
            None => ()
          }
        }
      }
      match abort_msg {
        Some(m) => raise @io.IoError::Invalid(m)
        None => ()
      }
      if explain {
        println(
          "(pushed " +
          pushed +
          "; candidates " +
          total_cands.to_string() +
          "; segments_skipped " +
          skipped.to_string() +
          ")",
        )
      }
      if json {
        eprintln(matches_summary(hits, truncated, max_hits) + " (indexed)")
      } else {
        println(matches_summary(hits, truncated, max_hits) + " (indexed)")
      }
    })
    return
  }
  run_read_snapshot(dir, log => {
    let mut hits = 0
    let collected : Array[@core.Record] = []
    let mut stop = false
    let mut truncated = false
    let mut abort_msg : String? = None
    for seg in log.segments {
      if stop {
        break
      }
      if abort_msg is Some(_) {
        break
      }
      // Pushdown (4.2): skip segments whose time range is disjoint from the
      // [since, until] bounds (segment-granularity skipping via min_ts/max_ts).
      if seg.record_count > 0 {
        match since_ts {
          Some(t) => if seg.max_ts < t { continue }
          None => ()
        }
        match until_ts {
          Some(t) => if seg.min_ts > t { continue }
          None => ()
        }
      }
      qg.check(seg.size)
      let mut seen_in_seg : Int32 = 0
      seg.for_each(seg.base_offset, seg.next_offset, rec => {
        seen_in_seg = seen_in_seg + 1
        // Record-granularity timeout sampling (4.6): segment-level checks
        // alone miss a runaway scan inside one huge segment.
        if seen_in_seg % 512 == 0 {
          match qg.check_soft(0) {
            Some(m) => abort_msg = Some(m)
            None => ()
          }
        }
        if stop || abort_msg is Some(_) {
          return
        }
        if !scope_allows_key(scope, rec.key) {
          return
        }
        let mut hit = true
        match since_ts {
          Some(t) => if rec.timestamp < t { hit = false }
          None => ()
        }
        match until_ts {
          Some(t) => if rec.timestamp > t { hit = false }
          None => ()
        }
        if hit {
          // Same raw-value prefilter as the indexed path: a keyword that is
          // absent from the stored value can never match the parsed-field
          // filter, so skip the field flattening for the vast majority.
          match contains_b {
            Some(c) => if !@core.bytes_contains_ci(rec.value, c) { hit = false }
            None => ()
          }
        }
        if hit {
          // Same as the indexed path: flatten JSON values so unified-schema
          // filtering and range levels cover SDK-style JSON records.
          let fields = ctx_value_fields(rec.value)
          let mut lv : Bytes? = None
          for pair in fields {
            if @core.canonical_field(pair.0) == 1 {
              lv = Some(pair.1)
            }
          }
          let lr = match lv {
            Some(l) => @core.level_rank(follow_lower_ascii(l))
            None => -1
          }
          let ranged = match min_rank {
            Some(_) => true
            None =>
              match max_rank {
                Some(_) => true
                None => false
              }
          }
          if ranged {
            // A range filter requires a known level: unknown levels are
            // excluded (consistent with the field-column pushdown).
            if lr < 0 {
              hit = false
            } else {
              match min_rank {
                Some(rk) => if lr < rk { hit = false }
                None => ()
              }
              match max_rank {
                Some(rk) => if lr > rk { hit = false }
                None => ()
              }
            }
          }
          if hit {
            hit = @core.schema_matches(
              fields,
              rec.key,
              rec.value,
              level_b,
              service_b,
              host_b,
              trace_b,
              contains_b,
            )
            // Custom `--where` refinement (4.2 third round).
            if hit {
              match field_ff {
                Some(ff) => if !field_filter_match(fields, ff) { hit = false }
                None => ()
              }
            }
          }
        }
        if hit {
          // The cap can be applied while scanning only when arrival order is
          // the output order. With --sort-by-time the earliest events may
          // arrive last, so capping here returned the first N arrivals and
          // dropped an older event that arrived later (2.3). Collect the whole
          // window, sort, then take the head.
          if !sort_by_time && max_hits >= 0 && hits >= max_hits {
            truncated = true
            stop = true
            return
          }
          if sort_by_time {
            collected.push(rec)
          } else if json {
            print_json_record(rec)
          } else {
            print_record(rec)
          }
          hits = hits + 1
        }
      })
    }
    match abort_msg {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    if sort_by_time {
      collected
      .mut_view()
      .sort_by(fn(a, b) {
        let c = a.timestamp.compare(b.timestamp)
        if c < 0 {
          -1
        } else if c > 0 {
          1
        } else {
          let d = a.offset.compare(b.offset)
          if d < 0 {
            -1
          } else if d > 0 {
            1
          } else {
            0
          }
        }
      })
      // Apply --limit to the event-time order, not the arrival order: the
      // collected window is complete here, so the head is the N earliest
      // events regardless of when they arrived.
      let total = collected.length()
      let mut show = total
      if max_hits >= 0 && total > max_hits {
        truncated = true
        show = max_hits
      }
      let mut k = 0
      while k < show {
        let rec = collected[k]
        if json {
          print_json_record(rec)
        } else {
          print_record(rec)
        }
        k = k + 1
      }
      hits = show
    }
    if json {
      eprintln(matches_summary(hits, truncated, max_hits))
    } else {
      println(matches_summary(hits, truncated, max_hits))
    }
  })
}

///|
/// Print the records around `offset`: up to `--before N` (default 3) before
/// and `--after N` (default 3) after it, clamped to the log bounds. The
/// target record itself is included (crossing segment boundaries as needed).
fn cmd_context(
  dir : String,
  offset : String,
  before : String?,
  after : String?,
  trace_id : String?,
  service : String?,
  thread_id : String?,
  sort_by_time : Bool,
  json : Bool,
  timeout : String?,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  let target = parse_offset(offset)
  let b = match before {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid before: " + s)
      }
    None => 3
  }
  let a = match after {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid after: " + s)
      }
    None => 3
  }
  // A negative side would silently change the shape (the before ring never
  // grows, the after loop exits before the first neighbour) instead of the
  // requested N; refuse it like every other count option.
  if b < 0 {
    raise @io.IoError::Invalid("before must be >= 0: " + b.to_string())
  }
  if a < 0 {
    raise @io.IoError::Invalid("after must be >= 0: " + a.to_string())
  }
  // 4.6 query protection covers context too: the anchor scan reads from the
  // start of the log up to the anchor, so it takes the same concurrency slot,
  // tenant quota, timeout and scan budget as every other reader. The scan
  // runs on a snapshot (4.6) — the directory lock is only held while the
  // segments are opened, so ingestion keeps flowing during a deep context
  // lookup.
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let timeout_val : Int64 = parse_timeout_ms(timeout)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: timeout_val,
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  run_read_snapshot(dir, log => {
    if target >= log.next_offset() {
      raise @io.IoError::Invalid("offset out of range: " + offset)
    }
    // 6.1: the anchor itself must be inside the role's data scope; otherwise
    // context would leak a cross-project record (and its neighbours).
    match log.get(target) {
      Some(anchor) => require_scope(dir, "context", anchor.key)
      None =>
        raise @io.IoError::Invalid(
          "offset has no record (expired or compacted): " + offset,
        )
    }
    // Correlation predicates (4.4): explicit values, or `auto` extracted from
    // the anchor record (KV or JSON, with field-name normalization).
    let trace_auto = match trace_id {
      Some(t) => t == "auto"
      None => false
    }
    let thread_auto = match thread_id {
      Some(t) => t == "auto"
      None => false
    }
    let mut anchor_value : Bytes? = None
    if trace_auto || thread_auto {
      let anchor = log.get(target) catch { _ => None }
      match anchor {
        Some(rec) => anchor_value = Some(rec.value)
        None => ()
      }
    }
    let trace_filter : Bytes? = match trace_id {
      Some(t) =>
        if t == "auto" {
          match anchor_value {
            Some(v) =>
              match ctx_field_value(v, [b"trace_id", b"trace"]) {
                Some(x) =>
                  if x.length() == 0 {
                    raise @io.IoError::Invalid(
                      "anchor has an empty trace_id; pass --trace-id <id>",
                    )
                  } else {
                    Some(x)
                  }
                None =>
                  raise @io.IoError::Invalid(
                    "anchor has no trace_id for --trace-id auto; pass an explicit id or omit auto",
                  )
              }
            None =>
              raise @io.IoError::Invalid(
                "anchor record unavailable for --trace-id auto",
              )
          }
        } else {
          Some(@utf8.encode(t))
        }
      None => None
    }
    let thread_filter : Bytes? = match thread_id {
      Some(t) =>
        if t == "auto" {
          match anchor_value {
            Some(v) =>
              match ctx_field_value(v, [b"thread_id", b"thread"]) {
                Some(x) =>
                  if x.length() == 0 {
                    raise @io.IoError::Invalid(
                      "anchor has an empty thread_id; pass --thread-id <id>",
                    )
                  } else {
                    Some(x)
                  }
                None =>
                  raise @io.IoError::Invalid(
                    "anchor has no thread_id for --thread-id auto; pass an explicit id or omit auto",
                  )
              }
            None =>
              raise @io.IoError::Invalid(
                "anchor record unavailable for --thread-id auto",
              )
          }
        } else {
          Some(@utf8.encode(t))
        }
      None => None
    }
    let service_filter : Bytes? = match service {
      Some(sv) => Some(@utf8.encode(sv))
      None => None
    }
    let correlating = match trace_filter {
      Some(_) => true
      None =>
        match thread_filter {
          Some(_) => true
          None =>
            match service_filter {
              Some(_) => true
              None => false
            }
        }
    }
    let before_n = b
    let after_n = a
    let ring : Array[@core.Record] = []
    let mut out_after = 0
    let window : Array[@core.Record] = []
    // Scan budget: a context lookup near the tail of a large log walks every
    // segment, so account the whole scan set up front like search does.
    for seg in log.segments {
      qg.check(seg.size)
    }
    let mut seen = 0
    let mut abort_msg : String? = None
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      seen = seen + 1
      // Record-granularity timeout sampling (4.6): segment-level checks alone
      // miss a runaway scan inside one huge segment.
      if seen % 512 == 0 {
        match qg.check_soft(0) {
          Some(m) => abort_msg = Some(m)
          None => ()
        }
      }
      if abort_msg is Some(_) {
        return false
      }
      if !scope_allows_key(scope, rec.key) {
        return true
      }
      if rec.offset == target {
        for r in ring {
          window.push(r)
        }
        window.push(rec)
        return true
      }
      let mut m = true
      if correlating {
        let fields = ctx_value_fields(rec.value)
        let rtv = ctx_field_from_pairs(fields, [b"trace_id", b"trace"])
        let rsv = ctx_field_from_pairs(fields, [b"service"])
        let rth = ctx_field_from_pairs(fields, [b"thread_id", b"thread"])
        match trace_filter {
          Some(tv) =>
            match rtv {
              Some(v) => if !ctx_bytes_eq_ci(v, tv) { m = false }
              None => m = false
            }
          None => ()
        }
        if m {
          match service_filter {
            Some(sv) =>
              if !ctx_bytes_eq_ci(rec.key, sv) &&
                (match rsv {
                  Some(v) => !ctx_bytes_eq_ci(v, sv)
                  None => true
                }) {
                m = false
              }
            None => ()
          }
        }
        if m {
          match thread_filter {
            Some(tv) =>
              match rth {
                Some(v) => if !ctx_bytes_eq_ci(v, tv) { m = false }
                None => m = false
              }
            None => ()
          }
        }
      }
      if rec.offset < target {
        // Before the anchor: keep the last `before_n` matching records.
        if m {
          ring.push(rec)
          if ring.length() > before_n {
            ignore(ring.remove(0))
          }
        }
      } else {
        // After the anchor: collect the first `after_n` matching records.
        if m && out_after < after_n {
          window.push(rec)
          out_after = out_after + 1
        }
        if out_after >= after_n {
          return false
        }
      }
      true
    })
    match abort_msg {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    // Event-time order (4.4) for out-of-order delivery; ties keep offset order.
    if sort_by_time {
      window
      .mut_view()
      .sort_by(fn(x, y) {
        if x.timestamp < y.timestamp {
          -1
        } else if x.timestamp > y.timestamp {
          1
        } else if x.offset < y.offset {
          -1
        } else if x.offset > y.offset {
          1
        } else {
          0
        }
      })
    }
    for r in window {
      if json {
        print_json_record(r)
      } else {
        print_record(r)
      }
    }
    if !json {
      println("(" + window.length().to_string() + " records)")
    }
  })
}

///|
/// Increment the count for a byte-keyed bucket.
fn bump_bytes(counts : @hashmap.HashMap[Bytes, Int32], key : Bytes) -> Unit {
  match counts.get(key) {
    Some(c) => counts.set(key, c + 1)
    None => counts.set(key, 1)
  }
}

///|
/// Increment the count for a string-keyed bucket.
fn bump_string(counts : @hashmap.HashMap[String, Int32], key : String) -> Unit {
  match counts.get(key) {
    Some(c) => counts.set(key, c + 1)
    None => counts.set(key, 1)
  }
}

///|
/// Increment the count for an Int64-keyed bucket (trend buckets are numeric
/// epoch starts, so the per-record path avoids formatting a label + hashing
/// a String; only the handful of present buckets are formatted on output).
fn bump_i64(counts : @hashmap.HashMap[Int64, Int32], key : Int64) -> Unit {
  match counts.get(key) {
    Some(c) => counts.set(key, c + 1)
    None => counts.set(key, 1)
  }
}

///|
/// Start of the UTC bucket containing `ts` for `trend` (5.1). Negative
/// timestamps clamp to the epoch, matching `format_utc` (which treats them
/// as 1970-01-01 00:00) so numeric bucketing and the printed labels agree.
fn trend_bucket_start(ts : Int64, bucket : String) -> Int64 {
  let width : Int64 = if bucket == "minute" {
    60_000L
  } else if bucket == "hour" {
    3_600_000L
  } else {
    86_400_000L
  }
  if ts <= 0 {
    (0 : Int64)
  } else {
    ts / width * width
  }
}

///|
/// Byte-wise lexicographic order; used to make same-count output stable.
fn bytes_lex(a : Bytes, b : Bytes) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n {
    let x = a.at(i).to_int()
    let y = b.at(i).to_int()
    if x != y {
      return if x < y { -1 } else { 1 }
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
/// Sort `(bucket, count)` pairs by count descending (template ascending as
/// tiebreaker, so same-count clusters print in a deterministic order) and
/// keep the top `top_n`.
fn top_counts(
  items : Array[(Bytes, Int32)],
  top_n : Int32,
) -> Array[(Bytes, Int32)] {
  items.sort_by(fn(a, b) {
    if a.1 > b.1 {
      -1
    } else if a.1 < b.1 {
      1
    } else {
      bytes_lex(a.0, b.0)
    }
  })
  let out : Array[(Bytes, Int32)] = []
  let n = if items.length() < top_n { items.length() } else { top_n }
  let mut i = 0
  while i < n {
    out.push(items[i])
    i = i + 1
  }
  out
}

///|
/// Multi-dimensional aggregation: count records per bucket and print the top
/// buckets. `--by` selects the dimension: `key` (default), `value`, `kind`,
/// `hour` (UTC hour label) or `prefix:<N>` (first N key bytes). `--kv-field
/// <name>` instead buckets by the `name=value` field inside the value
/// (records without it bucket as `<missing>`). `--match <text>` limits to
/// records containing the text (ASCII case-insensitive, key or value).
/// `--json` emits the buckets as JSON.

///|
/// Nearest-rank percentile of a sorted array: `vals[ceil(q*n]-1]`, clamped
/// into range (zero dependency — no ceil/math import).
fn pct_of(sorted : Array[Double], q : Double) -> Double {
  let n = sorted.length()
  // An empty sample set has no percentile. Callers that can see an empty
  // window (watch --metric-stat p95 on a quiet store) used to index [0] and
  // abort the whole process with a PanicError; 0.0 keeps the evaluation
  // alive and the samples > 0 guard then suppresses the alert.
  if n == 0 {
    return 0.0
  }
  let prod = q * n.to_double()
  let mut idx = prod.to_int()
  if prod > idx.to_double() {
    idx = idx + 1
  }
  idx = idx - 1
  if idx < 0 {
    idx = 0
  }
  if idx >= n {
    idx = n - 1
  }
  sorted[idx]
}

///|
/// Percent for the dashboard text panel: raw Double toString prints long
/// fractions (`30.76923076923077%`), which is unreadable on a wallboard.
/// Round to two decimals.
fn fmt_pct(v : Double) -> String {
  let r = (v * 100.0 + 0.5).to_int().to_double() / 100.0
  r.to_string()
}

///|
/// Multi-dimensional count/quantile aggregation (5.1). Group dimensions are
/// record key/value/kind/UTC hour/key prefix or a value field (`--kv-field`,
/// KV or JSON-flattened). `--quantile` adds per-bucket count/min/avg/
/// p50/p95/p99/max. Bounded by `--since`/`--until` (default last 24h,
/// `--since 0` for everything) with segment min_ts/max_ts pushdown; shares
/// the 4.6 query slot/timeout/scan budget and scans outside the writer lock.
fn cmd_aggregate(
  dir : String,
  by : String,
  kv_field : String?,
  match_text : String?,
  top : String?,
  json : Bool,
  quantile : String?,
  since : String?,
  until : String?,
  require_time : Bool,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  let top_n = match top {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid top count: " + s)
      }
    None => 20
  }
  if top_n <= 0 {
    // A negative or zero --top silently showed zero buckets (top_counts'
    // min(length, top_n) made the loop vanish), which reads like an empty
    // dataset rather than the parameter error it is — same refusal the
    // dashboard already had (5.1 fourth round).
    raise @io.IoError::Invalid("top must be positive")
  }
  let is_prefix = by.has_prefix("prefix:")
  let prefix_n = if is_prefix {
    @string.parse_int(by[7:by.length()].to_owned()) catch {
      _ => raise @io.IoError::Invalid("invalid prefix dimension: " + by)
    }
  } else {
    0
  }
  if by != "key" && by != "value" && by != "kind" && by != "hour" && !is_prefix {
    raise @io.IoError::Invalid(
      "invalid dimension: " + by + " (key|value|kind|hour|prefix:N)",
    )
  }
  let needle : Bytes? = match match_text {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let field : Bytes? = match kv_field {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let qfield : Bytes? = match quantile {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  // Resolved once per pass: the KV fast path needs the canonical slot of each
  // target on every record, and the targets never change mid-aggregation.
  let field_slot : Int32 = match field {
    Some(f) => @core.canonical_field(f)
    None => -1
  }
  let quant_slot : Int32 = match qfield {
    Some(f) => @core.canonical_field(f)
    None => -1
  }
  // Time scoping (5.1): aggregations are bounded like query/search (4.3) and
  // pushed down to segment min_ts/max_ts. `--since 0` is an explicit
  // full-history aggregation; --until alone ends the default window there.
  let (agg_lo, agg_hi) = resolve_time_window(
    "aggregate", since, until, require_time, json,
  )
  let since_ts : Int64? = Some(agg_lo)
  let until_ts : Int64? = Some(agg_hi)
  // 5.1 production guards: share the 4.6 query slot/guard and scan outside
  // the writer lock, so a slow aggregation does not stall ingestion.
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: query_timeout_ms(),
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  run_read_snapshot(dir, log => {
    let counts : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
    let qvals : @hashmap.HashMap[Bytes, Array[Double]] = @hashmap.HashMap::HashMap([],
    )
    let mut skipped : Int32 = 0
    let mut abort_msg : String? = None
    for seg in log.segments {
      if abort_msg is Some(_) {
        break
      }
      if seg.record_count > 0 {
        match since_ts {
          Some(t) => if seg.max_ts < t { continue }
          None => ()
        }
        match until_ts {
          Some(t) => if seg.min_ts > t { continue }
          None => ()
        }
      }
      qg.check(seg.size)
      let mut seen = 0
      seg.for_each(seg.base_offset, seg.next_offset, rec => {
        seen = seen + 1
        if seen % 512 == 0 {
          match qg.check_soft(0) {
            Some(m) => abort_msg = Some(m)
            None => ()
          }
        }
        if abort_msg is Some(_) {
          return
        }
        if !scope_allows_key(scope, rec.key) {
          return
        }
        let mut in_time = true
        match since_ts {
          Some(t) => if rec.timestamp < t { in_time = false }
          None => ()
        }
        match until_ts {
          Some(t) => if rec.timestamp > t { in_time = false }
          None => ()
        }
        if !in_time {
          return
        }
        let pass = match needle {
          Some(n) =>
            match_needle(rec.key, n, true) || match_needle(rec.value, n, true)
          None => true
        }
        if pass {
          // One value parse per record: the grouping field and the quantile
          // field come from the same logfmt line. The in-place scan copies
          // only the matching values; JSON/quoted shapes take the general
          // flattener so both paths agree on what the field is.
          let (field_val, quant_val) = if field is Some(_) || qfield is Some(_) {
            let (fv, qv, fallback) = ctx_scan_kv_two(
              rec.value,
              field,
              qfield,
              field_slot,
              quant_slot,
            )
            if fallback {
              ctx_extract_two_fields(ctx_value_fields(rec.value), field, qfield)
            } else {
              (fv, qv)
            }
          } else {
            ((None : Bytes?), (None : Bytes?))
          }
          let bucket : Bytes = match field {
            Some(_) =>
              match field_val {
                Some(v) => v
                None => b"<missing>"
              }
            None =>
              if by == "value" {
                rec.value
              } else if by == "kind" {
                if rec.is_delete() {
                  b"delete"
                } else {
                  b"put"
                }
              } else if by == "hour" {
                @utf8.encode(@core.format_utc(rec.timestamp, "hour"))
              } else if is_prefix {
                let len = if prefix_n < rec.key.length() {
                  prefix_n
                } else {
                  rec.key.length()
                }
                @core.slice(rec.key, 0, len)
              } else {
                rec.key
              }
          }
          match qfield {
            Some(_) =>
              match quant_val {
                Some(raw) => {
                  let d_opt = match parse_duration_int_bytes(raw) {
                    Some(d) => Some(d)
                    None => parse_duration_ms(@utf8.decode_lossy(raw))
                  }
                  match d_opt {
                    Some(d) =>
                      match qvals.get(bucket) {
                        Some(arr) => arr.push(d)
                        None => qvals.set(bucket, [d])
                      }
                    None => skipped = skipped + 1
                  }
                }
                None => skipped = skipped + 1
              }
            None => ()
          }
          bump_bytes(counts, bucket)
        }
      })
    }
    match abort_msg {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    let items : Array[(Bytes, Int32)] = []
    for k in counts.keys() {
      match counts.get(k) {
        Some(c) => items.push((k, c))
        None => ()
      }
    }
    let shown = top_counts(items, top_n)
    match qfield {
      Some(qf) => {
        // Quantile table (5.1): count/min/avg/p50/p95/p99/max per bucket,
        // buckets ordered by record count (same --top clipping).
        let qf_str = bytes_to_string(qf)
        if json {
          let by_label = match kv_field {
            Some(f) => "kv:" + f
            None => by
          }
          let mut s = "{\"by\":\"" +
            by_label +
            "\",\"quantile\":\"" +
            qf_str +
            "\",\"buckets\":["
          let mut first = true
          for item in shown {
            match qvals.get(item.0) {
              Some(vals) => {
                vals
                .mut_view()
                .sort_by(fn(a, b) {
                  if a < b {
                    -1
                  } else if a > b {
                    1
                  } else {
                    0
                  }
                })
                let n = vals.length()
                let mut sum : Double = 0.0
                for v in vals {
                  sum = sum + v
                }
                if !first {
                  s = s + ","
                }
                first = false
                s = s +
                  "{\"bucket\":\"" +
                  json_escape_str(bytes_to_string(item.0)) +
                  "\",\"count\":" +
                  n.to_string() +
                  ",\"min\":" +
                  vals[0].to_string() +
                  ",\"avg\":" +
                  (sum / n.to_double()).to_string() +
                  ",\"p50\":" +
                  pct_of(vals, 0.5).to_string() +
                  ",\"p95\":" +
                  pct_of(vals, 0.95).to_string() +
                  ",\"p99\":" +
                  pct_of(vals, 0.99).to_string() +
                  ",\"max\":" +
                  vals[n - 1].to_string() +
                  "}"
              }
              None => ()
            }
          }
          s = s +
            "],\"skipped\":" +
            skipped.to_string() +
            ",\"total_buckets\":" +
            counts.length().to_string() +
            "}"
          println(s)
        } else {
          println("count  min  avg  p50  p95  p99  max  bucket")
          for item in shown {
            match qvals.get(item.0) {
              Some(vals) => {
                vals
                .mut_view()
                .sort_by(fn(a, b) {
                  if a < b {
                    -1
                  } else if a > b {
                    1
                  } else {
                    0
                  }
                })
                let n = vals.length()
                let mut sum : Double = 0.0
                for v in vals {
                  sum = sum + v
                }
                println(
                  n.to_string() +
                  "  " +
                  vals[0].to_string() +
                  "  " +
                  (sum / n.to_double()).to_string() +
                  "  " +
                  pct_of(vals, 0.5).to_string() +
                  "  " +
                  pct_of(vals, 0.95).to_string() +
                  "  " +
                  pct_of(vals, 0.99).to_string() +
                  "  " +
                  vals[n - 1].to_string() +
                  "  " +
                  bytes_to_string(item.0),
                )
              }
              None => ()
            }
          }
          println(
            "(" +
            counts.length().to_string() +
            " buckets, " +
            skipped.to_string() +
            " skipped)",
          )
        }
      }
      None =>
        if json {
          let by_label = match kv_field {
            Some(f) => "kv:" + f
            None => by
          }
          let mut s = "{\"by\":\"" + by_label + "\",\"buckets\":["
          let mut first = true
          for item in shown {
            if !first {
              s = s + ","
            }
            first = false
            s = s +
              "{\"bucket\":\"" +
              json_escape_str(bytes_to_string(item.0)) +
              "\",\"count\":" +
              item.1.to_string() +
              "}"
          }
          s = s + "],\"total_buckets\":" + counts.length().to_string() + "}"
          println(s)
        } else {
          println("count  bucket")
          for item in shown {
            println(item.1.to_string() + "  " + bytes_to_string(item.0))
          }
          println("(" + counts.length().to_string() + " buckets)")
        }
    }
  })
}

///|
/// Sorted-in-place latency samples for an optional bucket array (empty when
/// the bucket has no numeric samples), shared by the trend/JSON rendering.
fn sorted_latency(vals : Array[Double]?) -> Array[Double] {
  match vals {
    Some(a) => {
      a
      .mut_view()
      .sort_by(fn(x, y) { if x < y { -1 } else if x > y { 1 } else { 0 } })
      a
    }
    None => []
  }
}

///|
/// Ops dashboard (5.5, optimized): one scan, one panel for daily inspection —
/// volume histogram with per-bucket error rate, **per-bucket latency trend**
/// (p50/p95/p99/max when `--quantile-field` is set), window totals, window
/// latency quantiles, and a **switchable dimension breakdown** (`--by
/// service|level|host|key`, default service). Time-scoped by `--last <sec>`
/// (default 3600) or an absolute `--since/--until` window for historical
/// drill-down (`--since 0` is the full history). Uses segment min_ts/max_ts
/// pushdown, the 4.6 query slot/timeout/scan budget and a snapshot read, so a
/// slow panel never stalls ingestion. Values are parsed from KV text or JSON
/// objects (2.1 flattening), so SDK-appended structured logs work; error =
/// severity rank >= 3 from a recognized level field (case-insensitive), or —
/// only when no level field exists — a literal "error" substring (avoids the
/// old false positive on `{"level":"INFO","msg":"no error"}`). The panel
/// calls out the worst windows: a `peak errors` line (highest per-bucket
/// error rate) and a `peak latency p95` line, both with **record-level
/// --since/--until bounds** repeated in the drill-down hint — the operator
/// copies them instead of converting bucket labels to epoch ms; the JSON
/// summary carries the same bounds (`peak`/`latency_peak`). Percentages print
/// rounded to two decimals on the text panel; per-bucket/dimension samples
/// are sorted once and shared across renderers.
fn cmd_dashboard(
  dir : String,
  last_sec : String,
  bucket : String,
  quantile_field : String?,
  service : String?,
  since : String?,
  until : String?,
  by : String,
  top : String,
  json : Bool,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  if bucket != "minute" && bucket != "hour" && bucket != "day" {
    raise @io.IoError::Invalid(
      "invalid bucket: " + bucket + " (minute|hour|day)",
    )
  }
  if by != "service" && by != "level" && by != "host" && by != "key" {
    raise @io.IoError::Invalid(
      "invalid dimension: " + by + " (service|level|host|key)",
    )
  }
  let top_n = @string.parse_int(top) catch {
    _ => raise @io.IoError::Invalid("invalid top: " + top)
  }
  if top_n <= 0 {
    raise @io.IoError::Invalid("top must be positive")
  }
  let last_ms = (@string.parse_int64(last_sec) catch {
      _ => raise @io.IoError::Invalid("invalid last: " + last_sec)
    }) *
    (1000 : Int64)
  if last_ms <= 0 {
    raise @io.IoError::Invalid("last must be positive")
  }
  let since_ts : Int64? = match since {
    Some(s) => Some(parse_ts_arg("since", s))
    None => None
  }
  let until_ts : Int64? = match until {
    Some(s) => Some(parse_ts_arg("until", s))
    None => None
  }
  match (since_ts, until_ts) {
    (Some(f), Some(u)) =>
      if u < f {
        raise @io.IoError::Invalid("until must not be before since")
      }
    _ => ()
  }
  let now = now_ms()
  let from_ts = match since_ts {
    Some(f) => f
    None =>
      match until_ts {
        Some(u) => u - last_ms
        None => now - last_ms
      }
  }
  let to_ts = match until_ts {
    Some(u) => u
    None => now
  }
  if to_ts < from_ts {
    raise @io.IoError::Invalid("time window is empty (until < since)")
  }
  let window_sec = (to_ts - from_ts) / (1000 : Int64)
  let qfield : Bytes? = match quantile_field {
    Some(f) => Some(@utf8.encode(f))
    None => None
  }
  let service_b : Bytes? = match service {
    Some(sv) => Some(@utf8.encode(sv))
    None => None
  }
  let level_names : Array[Bytes] = [
    b"level", b"severity", b"severity_text", b"lvl", b"loglevel", b"log.level",
  ]
  let service_names : Array[Bytes] = [
    b"service", b"service.name", b"svc", b"app",
  ]
  let host_names : Array[Bytes] = [b"host", b"hostname", b"host.name", b"node"]
  // 4.6 production guards: share the query slot/guard and scan outside the
  // writer lock (snapshot read), so a slow panel cannot stall ingestion.
  // Create the directory first: slot lookup on a missing path would loop and
  // masquerade as "too many concurrent queries" on a fresh inspection target.
  ignore(@backend_native.ensure_dir(dir))
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: query_timeout_ms(),
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  run_read_snapshot(dir, log => {
    let bucket_total : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([],
    )
    let bucket_err : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([],
    )
    let bucket_lat : @hashmap.HashMap[String, Array[Double]] = @hashmap.HashMap::HashMap([],
    )
    // Per-bucket record time bounds: the peak drill-down hint carries the
    // concrete --since/--until values so the operator can copy them directly
    // instead of converting bucket labels to epoch ms by hand.
    let bucket_first_ts : @hashmap.HashMap[String, Int64] = @hashmap.HashMap::HashMap([],
    )
    let bucket_last_ts : @hashmap.HashMap[String, Int64] = @hashmap.HashMap::HashMap([],
    )
    let dim_total : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
    let dim_err : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
    let dim_lat : @hashmap.HashMap[Bytes, Array[Double]] = @hashmap.HashMap::HashMap([],
    )
    let svc_counts : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([],
    )
    let qvals : Array[Double] = []
    let mut total = 0
    let mut errors = 0
    let mut aborted : String? = None
    for seg in log.segments {
      if aborted is Some(_) {
        break
      }
      if seg.record_count > 0 {
        // Pushdown: skip segments disjoint from the inspection window.
        if seg.max_ts < from_ts {
          continue
        }
        if seg.min_ts > to_ts {
          continue
        }
      }
      qg.check(seg.size)
      let mut seen = 0
      seg.for_each(seg.base_offset, seg.next_offset, rec => {
        seen = seen + 1
        if seen % 512 == 0 {
          match qg.check_soft(0) {
            Some(m) => aborted = Some(m)
            None => ()
          }
        }
        if aborted is Some(_) {
          return
        }
        if rec.timestamp < from_ts || rec.timestamp > to_ts {
          return
        }
        if !scope_allows_key(scope, rec.key) {
          return
        }
        let fields = ctx_value_fields(rec.value)
        // Unified schema (2.2) normalizes severity_number/PRIORITY onto the
        // band word and resolves container-prefixed service names. The panel
        // used to read only the literal level field, so severity_number=17
        // showed up as a separate dimension named "17" next to the same
        // level spelled ERROR in another record.
        let sf = @core.schema_from_fields(fields, (0 : Int64))
        let svc = match sf.service {
          Some(s) => s
          None =>
            match ctx_field_from_pairs(fields, service_names) {
              Some(s) => s
              None => rec.key
            }
        }
        match service_b {
          Some(sb) =>
            // Service values compare verbatim (case-insensitive), not
            // through the field-name squash: checkout-api and checkout_api
            // are different services and must not merge.
            if !ctx_bytes_eq_ci(svc, sb) && !ctx_bytes_eq_ci(rec.key, sb) {
              return
            }
          None => ()
        }
        total = total + 1
        let label = @core.format_utc(rec.timestamp, bucket)
        bump_string(bucket_total, label)
        match bucket_first_ts.get(label) {
          Some(v) =>
            if rec.timestamp < v {
              bucket_first_ts.set(label, rec.timestamp)
            }
          None => bucket_first_ts.set(label, rec.timestamp)
        }
        match bucket_last_ts.get(label) {
          Some(v) =>
            if rec.timestamp > v {
              bucket_last_ts.set(label, rec.timestamp)
            }
          None => bucket_last_ts.set(label, rec.timestamp)
        }
        let level_v : Bytes? = match sf.level {
          Some(l) => Some(l)
          None => ctx_field_from_pairs(fields, level_names)
        }
        let is_err = match level_v {
          Some(l) => @core.level_rank(follow_lower_ascii(l)) >= 3
          None => match_needle(rec.value, b"error", true)
        }
        if is_err {
          errors = errors + 1
          bump_string(bucket_err, label)
        }
        bump_bytes(svc_counts, svc)
        let dim : Bytes = if by == "level" {
          match level_v {
            Some(l) => follow_lower_ascii(l)
            None => b"<none>"
          }
        } else if by == "host" {
          match ctx_field_from_pairs(fields, host_names) {
            Some(h) => h
            None => b"<missing>"
          }
        } else if by == "key" {
          rec.key
        } else {
          svc
        }
        bump_bytes(dim_total, dim)
        if is_err {
          bump_bytes(dim_err, dim)
        }
        match qfield {
          Some(qf) =>
            match ctx_field_from_pairs(fields, [qf]) {
              Some(raw) => {
                let d_opt = parse_duration_ms(@utf8.decode_lossy(raw))
                match d_opt {
                  Some(d) => {
                    qvals.push(d)
                    match bucket_lat.get(label) {
                      Some(arr) => arr.push(d)
                      None => bucket_lat.set(label, [d])
                    }
                    match dim_lat.get(dim) {
                      Some(arr) => arr.push(d)
                      None => dim_lat.set(dim, [d])
                    }
                  }
                  None => ()
                }
              }
              None => ()
            }
          None => ()
        }
      })
    }
    match aborted {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    // Sorted bucket labels (oldest first).
    let labels : Array[String] = []
    for k in bucket_total.keys() {
      labels.push(k)
    }
    labels.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    let mut max_total : Int32 = 0
    let mut max_p95 : Double = 0.0
    // Sort each bucket once; the JSON/text renderers re-use this instead of
    // re-sorting the same samples on every pass.
    let bucket_sorted : @hashmap.HashMap[String, Array[Double]] = @hashmap.HashMap::HashMap([],
    )
    // Peak buckets: the worst error-rate and the worst p95 windows, with
    // their record-level time bounds so the drill-down hint carries concrete
    // --since/--until values (the operator used to convert bucket labels to
    // epoch ms by hand). The error peak floor is 0.0, not -1.0: a fully
    // healthy window (every bucket at 0%) must not print "peak errors: ...
    // (0% of N)" — a peak line on a healthy panel reads as an anomaly that
    // is not there. The p95 peak keeps -1.0 because p95=0 is a legitimate
    // sub-millisecond sample fact, not noise.
    let mut peak_err_label : String = ""
    let mut peak_err_rate : Double = 0.0
    let mut peak_p95_label : String = ""
    let mut peak_p95 : Double = -1.0
    for label in labels {
      match bucket_total.get(label) {
        Some(c) => if c > max_total { max_total = c }
        None => ()
      }
      let lat = sorted_latency(bucket_lat.get(label))
      bucket_sorted.set(label, lat)
      if lat.length() > 0 {
        let p = pct_of(lat, 0.95)
        if p > max_p95 {
          max_p95 = p
        }
        if p > peak_p95 {
          peak_p95 = p
          peak_p95_label = label
        }
      }
      let t = match bucket_total.get(label) {
        Some(c) => c
        None => 0
      }
      let e = match bucket_err.get(label) {
        Some(c) => c
        None => 0
      }
      if t > 0 {
        let rate = e.to_double() * 100.0 / t.to_double()
        if rate > peak_err_rate {
          peak_err_rate = rate
          peak_err_label = label
        }
      }
    }
    let peak_err_since : Int64 = match bucket_first_ts.get(peak_err_label) {
      Some(v) => v
      None => 0
    }
    let peak_err_until : Int64 = match bucket_last_ts.get(peak_err_label) {
      Some(v) => v
      None => 0
    }
    let peak_p95_since : Int64 = match bucket_first_ts.get(peak_p95_label) {
      Some(v) => v
      None => 0
    }
    let peak_p95_until : Int64 = match bucket_last_ts.get(peak_p95_label) {
      Some(v) => v
      None => 0
    }
    let err_rate : Double = if total > 0 {
      errors.to_double() * 100.0 / total.to_double()
    } else {
      0.0
    }
    // Dimension breakdown (default service, same shape as the old top list).
    let dim_items : Array[(Bytes, Int32)] = []
    for k in dim_total.keys() {
      match dim_total.get(k) {
        Some(c) => dim_items.push((k, c))
        None => ()
      }
    }
    let dim_top = top_counts(dim_items, top_n)
    let mut max_dim : Int32 = 0
    // Sort each dimension's samples once; JSON and text renderers share it.
    let dim_sorted : @hashmap.HashMap[Bytes, Array[Double]] = @hashmap.HashMap::HashMap([],
    )
    for item in dim_top {
      if item.1 > max_dim {
        max_dim = item.1
      }
      dim_sorted.set(item.0, sorted_latency(dim_lat.get(item.0)))
    }
    // Global quantile samples: sorted once, shared by the JSON and the text
    // renderer — both used to re-sort the same array on their own pass.
    match qfield {
      Some(_) =>
        qvals
        .mut_view()
        .sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
      None => ()
    }
    if json {
      let mut s = "{\"dir\":\"" +
        json_escape_str(dir) +
        "\",\"since\":" +
        from_ts.to_string() +
        ",\"until\":" +
        to_ts.to_string() +
        ",\"last_sec\":" +
        window_sec.to_string() +
        ",\"bucket\":\"" +
        bucket +
        "\",\"by\":\"" +
        by +
        "\",\"windows\":["
      let mut first = true
      for label in labels {
        let t = match bucket_total.get(label) {
          Some(c) => c
          None => 0
        }
        let e = match bucket_err.get(label) {
          Some(c) => c
          None => 0
        }
        let rate = if t > 0 {
          e.to_double() * 100.0 / t.to_double()
        } else {
          0.0
        }
        let lat = match bucket_sorted.get(label) {
          Some(a) => a
          None => []
        }
        let ln = lat.length()
        if !first {
          s = s + ","
        }
        first = false
        s = s +
          "{\"window\":\"" +
          label +
          "\",\"total\":" +
          t.to_string() +
          ",\"errors\":" +
          e.to_string() +
          ",\"err_pct\":" +
          rate.to_string() +
          ",\"latency\":{\"n\":" +
          ln.to_string() +
          ",\"p50\":" +
          (if ln > 0 { pct_of(lat, 0.5).to_string() } else { "0" }) +
          ",\"p95\":" +
          (if ln > 0 { pct_of(lat, 0.95).to_string() } else { "0" }) +
          ",\"p99\":" +
          (if ln > 0 { pct_of(lat, 0.99).to_string() } else { "0" }) +
          ",\"max\":" +
          (if ln > 0 { lat[ln - 1].to_string() } else { "0" }) +
          "}}"
      }
      s = s +
        "],\"summary\":{\"total\":" +
        total.to_string() +
        ",\"errors\":" +
        errors.to_string() +
        ",\"err_pct\":" +
        err_rate.to_string() +
        ",\"services\":" +
        svc_counts.length().to_string() +
        "}"
      if peak_err_label != "" {
        let pe = match bucket_err.get(peak_err_label) {
          Some(c) => c
          None => 0
        }
        let pt = match bucket_total.get(peak_err_label) {
          Some(c) => c
          None => 0
        }
        s = s +
          ",\"peak\":{\"window\":\"" +
          peak_err_label +
          "\",\"total\":" +
          pt.to_string() +
          ",\"errors\":" +
          pe.to_string() +
          ",\"since\":" +
          peak_err_since.to_string() +
          ",\"until\":" +
          peak_err_until.to_string() +
          "}"
      }
      if qfield is Some(_) && peak_p95_label != "" {
        s = s +
          ",\"latency_peak\":{\"window\":\"" +
          peak_p95_label +
          "\",\"p95\":" +
          peak_p95.to_string() +
          ",\"since\":" +
          peak_p95_since.to_string() +
          ",\"until\":" +
          peak_p95_until.to_string() +
          "}"
      }
      match qfield {
        Some(qf) => {
          let n = qvals.length()
          let mut sum : Double = 0.0
          for v in qvals {
            sum = sum + v
          }
          let avg = if n > 0 { sum / n.to_double() } else { 0.0 }
          s = s +
            ",\"quantile\":{\"field\":\"" +
            bytes_to_string(qf) +
            "\",\"n\":" +
            n.to_string() +
            ",\"min\":" +
            (if n > 0 { qvals[0].to_string() } else { "0" }) +
            ",\"avg\":" +
            avg.to_string() +
            ",\"p50\":" +
            (if n > 0 { pct_of(qvals, 0.5).to_string() } else { "0" }) +
            ",\"p95\":" +
            (if n > 0 { pct_of(qvals, 0.95).to_string() } else { "0" }) +
            ",\"p99\":" +
            (if n > 0 { pct_of(qvals, 0.99).to_string() } else { "0" }) +
            ",\"max\":" +
            (if n > 0 { qvals[n - 1].to_string() } else { "0" }) +
            "}"
        }
        None => ()
      }
      s = s + ",\"dimensions\":["
      let mut first_dim = true
      for item in dim_top {
        let dt = item.1
        let de = match dim_err.get(item.0) {
          Some(c) => c
          None => 0
        }
        let drate = if dt > 0 {
          de.to_double() * 100.0 / dt.to_double()
        } else {
          0.0
        }
        let dlat = match dim_sorted.get(item.0) {
          Some(a) => a
          None => []
        }
        let dn = dlat.length()
        if !first_dim {
          s = s + ","
        }
        first_dim = false
        s = s +
          "{\"name\":\"" +
          json_escape_str(bytes_to_string(item.0)) +
          "\",\"total\":" +
          dt.to_string() +
          ",\"errors\":" +
          de.to_string() +
          ",\"err_pct\":" +
          drate.to_string() +
          ",\"latency\":{\"n\":" +
          dn.to_string() +
          ",\"p50\":" +
          (if dn > 0 { pct_of(dlat, 0.5).to_string() } else { "0" }) +
          ",\"p95\":" +
          (if dn > 0 { pct_of(dlat, 0.95).to_string() } else { "0" }) +
          ",\"p99\":" +
          (if dn > 0 { pct_of(dlat, 0.99).to_string() } else { "0" }) +
          ",\"max\":" +
          (if dn > 0 { dlat[dn - 1].to_string() } else { "0" }) +
          "}}"
      }
      s = s + "]}"
      println(s)
    } else {
      println(
        "=== dashboard: " +
        dir +
        " (since " +
        from_ts.to_string() +
        " until " +
        to_ts.to_string() +
        " / " +
        window_sec.to_string() +
        "s, bucket " +
        bucket +
        ", by " +
        by +
        ") ===",
      )
      println("volume & errors:")
      if labels.length() == 0 {
        println("(no records in window)")
      }
      for label in labels {
        let t = match bucket_total.get(label) {
          Some(c) => c
          None => 0
        }
        let e = match bucket_err.get(label) {
          Some(c) => c
          None => 0
        }
        let rate = if t > 0 {
          e.to_double() * 100.0 / t.to_double()
        } else {
          0.0
        }
        let bars = if max_total > 0 {
          (t.to_double() * 40.0 / max_total.to_double()).to_int()
        } else {
          0
        }
        let bar = {
          let sb = StringBuilder()
          let mut k = 0
          while k < bars {
            sb.write_char('#')
            k = k + 1
          }
          sb.to_string()
        }
        println(
          label +
          "  " +
          t.to_string() +
          "  err=" +
          e.to_string() +
          " (" +
          fmt_pct(rate) +
          "%)  |" +
          bar,
        )
      }
      println(
        "summary: total=" +
        total.to_string() +
        " errors=" +
        errors.to_string() +
        " err_rate=" +
        fmt_pct(err_rate) +
        "% services=" +
        svc_counts.length().to_string(),
      )
      if peak_err_label != "" {
        let pe = match bucket_err.get(peak_err_label) {
          Some(c) => c
          None => 0
        }
        let pt = match bucket_total.get(peak_err_label) {
          Some(c) => c
          None => 0
        }
        let prate = if pt > 0 {
          pe.to_double() * 100.0 / pt.to_double()
        } else {
          0.0
        }
        println(
          "peak errors: " +
          peak_err_label +
          " err=" +
          pe.to_string() +
          " (" +
          fmt_pct(prate) +
          "% of " +
          pt.to_string() +
          ")  [drill: --since " +
          peak_err_since.to_string() +
          " --until " +
          peak_err_until.to_string() +
          "]",
        )
      }
      match qfield {
        Some(qf) => {
          println("latency trend (" + bytes_to_string(qf) + ", p95 bars):")
          for label in labels {
            let lat = match bucket_sorted.get(label) {
              Some(a) => a
              None => []
            }
            let n = lat.length()
            if n > 0 {
              let p95 = pct_of(lat, 0.95)
              let bars = if max_p95 > 0.0 {
                (p95 * 40.0 / max_p95).to_int()
              } else {
                0
              }
              let bar = {
                let sb = StringBuilder()
                let mut k = 0
                while k < bars {
                  sb.write_char('#')
                  k = k + 1
                }
                sb.to_string()
              }
              println(
                label +
                "  n=" +
                n.to_string() +
                " p50=" +
                pct_of(lat, 0.5).to_string() +
                " p95=" +
                p95.to_string() +
                " p99=" +
                pct_of(lat, 0.99).to_string() +
                " max=" +
                lat[n - 1].to_string() +
                "  |" +
                bar,
              )
            }
          }
          if peak_p95_label != "" {
            println(
              "peak latency p95: " +
              peak_p95_label +
              " p95=" +
              peak_p95.to_string() +
              "  [drill: --since " +
              peak_p95_since.to_string() +
              " --until " +
              peak_p95_until.to_string() +
              "]",
            )
          }
          let n = qvals.length()
          if n > 0 {
            let mut sum : Double = 0.0
            for v in qvals {
              sum = sum + v
            }
            println(
              "latency (" +
              bytes_to_string(qf) +
              ", n=" +
              n.to_string() +
              "): min=" +
              qvals[0].to_string() +
              " avg=" +
              (sum / n.to_double()).to_string() +
              " p50=" +
              pct_of(qvals, 0.5).to_string() +
              " p95=" +
              pct_of(qvals, 0.95).to_string() +
              " p99=" +
              pct_of(qvals, 0.99).to_string() +
              " max=" +
              qvals[n - 1].to_string(),
            )
          } else {
            println("latency: no numeric samples")
          }
        }
        None => ()
      }
      println(
        "dimension " +
        by +
        " (top " +
        dim_top.length().to_string() +
        " of " +
        dim_total.length().to_string() +
        "):",
      )
      for item in dim_top {
        let dt = item.1
        let de = match dim_err.get(item.0) {
          Some(c) => c
          None => 0
        }
        let drate = if dt > 0 {
          de.to_double() * 100.0 / dt.to_double()
        } else {
          0.0
        }
        let dlat = match dim_sorted.get(item.0) {
          Some(a) => a
          None => []
        }
        let dn = dlat.length()
        let p95 = if dn > 0 { pct_of(dlat, 0.95) } else { 0.0 }
        let bars = if max_dim > 0 {
          (dt.to_double() * 40.0 / max_dim.to_double()).to_int()
        } else {
          0
        }
        let bar = {
          let sb = StringBuilder()
          let mut k = 0
          while k < bars {
            sb.write_char('#')
            k = k + 1
          }
          sb.to_string()
        }
        let lat_part = match qfield {
          Some(_) =>
            " p95=" + p95.to_string() + (if dn > 0 { "" } else { " (n=0)" })
          None => ""
        }
        println(
          "  " +
          bytes_to_string(item.0) +
          "  total=" +
          dt.to_string() +
          " err=" +
          de.to_string() +
          " (" +
          fmt_pct(drate) +
          "%)" +
          lat_part +
          "  |" +
          bar,
        )
      }
      if peak_err_label != "" {
        println(
          "(drill-down: peak errors at " +
          peak_err_label +
          " → --since " +
          peak_err_since.to_string() +
          " --until " +
          peak_err_until.to_string() +
          " --bucket " +
          bucket +
          ", then trend/query/context)",
        )
      } else {
        println(
          "(drill-down: --since/--until <ms> --bucket minute, then trend/query/context)",
        )
      }
    }
  })
}

///|
/// Message-shaped text for NEW_PATTERN templates: prefer a message-ish field
/// (JSON flattened or KV), so volatile siblings (trace_id, latency, level)
/// do not split one error shape into many templates; fall back to the raw
/// value when no such field exists (plain-line logs keep their old shape).
/// JSON-shaped means a bare `{...}` (first byte) **or** a wrapper-prefixed
/// `... {...}` — the CRI/Docker/syslog production shapes that
/// `ctx_value_fields` (3.2/M222) already tolerate on the field side. The
/// wrapper shapes used to fall back to the raw value, whose timestamp
/// prefix normalized the whole line into `{<str>:<str>,...}` — every
/// distinct message collapsed into one undiscriminating template (5.2 fixed
/// the same shape for cluster; anomalies had not picked it up). KV/plain
/// lines keep the whole-value semantics: a KV `msg=db timeout` would stop
/// at the first space and collapse distinct errors to one word.
fn anomaly_error_text(
  rec : @core.Record,
  fields : Array[(Bytes, Bytes)],
) -> Bytes {
  let names : Array[Bytes] = [
    b"message", b"msg", b"body", b"error", b"exception", b"reason", b"detail",
  ]
  let is_json_shaped = rec.value.length() > 0 &&
    (rec.value.at(0).to_int() == 123 || match_needle(rec.value, b"{", false))
  if is_json_shaped {
    match ctx_field_from_pairs(fields, names) {
      Some(m) => m
      None => rec.value
    }
  } else {
    rec.value
  }
}

///|
/// Ops anomaly detection (5.6, optimized): zero-rule detection over a
/// baseline period and a recent period —
/// 1. VOLUME_SPIKE: recent minute buckets whose count exceeds the baseline
///    minute-bucket distribution (mean/std, z > --sigma);
/// 2. NEW_PATTERN: error templates present in the recent period but absent
///    from the baseline (count >= --min-count), with a sample;
/// 3. PATTERN_SPIKE: an error template that already existed in the baseline
///    whose recent count exceeds the duration-normalized baseline
///    expectation by `--spike-factor` (default 3x, and by at least
///    --min-count absolute growth) — total-volume z-scores miss composition
///    shifts (one pattern 4x while another drops) and the diff detector only
///    sees templates absent from the baseline, so a 4x surge on a known
///    error used to go completely unreported;
/// 4. SEASONAL_DEVIATION: an hour-of-day whose recent count deviates from the
///    baseline hour-of-day daily mean (Poisson approximation, z > --sigma).
/// Values accept KV text and JSON objects (2.1 flattening); errors are
/// severity rank >= 3 from a recognized level field (case-insensitive), or —
/// only when no level field exists — a literal "error" substring, so JSON
/// INFO messages mentioning "error" no longer become false patterns.
/// `--since/--until` select the recent window in absolute event time (the
/// baseline is the same-length period immediately before it) for
/// retrospective triage; without them the window is [now-recent, now].
/// `--service` scopes all detectors (key or schema service field,
/// case-insensitive). Uses the 4.6 query slot/timeout/scan budget, a snapshot
/// read and segment min_ts/max_ts pushdown, so a long pass cannot stall
/// ingestion.
fn cmd_anomalies(
  dir : String,
  baseline_sec : String,
  recent_sec : String,
  sigma : String,
  min_count : String,
  top : String,
  service : String?,
  spike_factor_s : String?,
  since : String?,
  until : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  let base_ms = (@string.parse_int64(baseline_sec) catch {
      _ => raise @io.IoError::Invalid("invalid baseline: " + baseline_sec)
    }) *
    (1000 : Int64)
  let rec_ms = (@string.parse_int64(recent_sec) catch {
      _ => raise @io.IoError::Invalid("invalid recent: " + recent_sec)
    }) *
    (1000 : Int64)
  if base_ms <= 0 || rec_ms <= 0 {
    raise @io.IoError::Invalid("baseline/recent must be positive")
  }
  let sigma_v = @string.parse_double(sigma) catch {
    _ => raise @io.IoError::Invalid("invalid sigma: " + sigma)
  }
  let min_cnt = @string.parse_int(min_count) catch {
    _ => raise @io.IoError::Invalid("invalid min-count: " + min_count)
  }
  let top_n = @string.parse_int(top) catch {
    _ => raise @io.IoError::Invalid("invalid top: " + top)
  }
  if min_cnt <= 0 {
    raise @io.IoError::Invalid("min-count must be positive")
  }
  if top_n <= 0 {
    raise @io.IoError::Invalid("top must be positive")
  }
  // Pattern-spike factor (detection 4): an existing error template whose
  // recent count exceeds the baseline expectation by this multiple (and by
  // at least --min-count absolute growth) reports as PATTERN_SPIKE. Default
  // 3x — total-volume z-scores miss composition shifts (one pattern 4x
  // while another drops), and the diff detector only sees new templates.
  let spike_factor_v : Double = match spike_factor_s {
    Some(v) => {
      let d = @string.parse_double(v) catch {
        _ => raise @io.IoError::Invalid("invalid spike-factor: " + v)
      }
      if d <= 1.0 {
        raise @io.IoError::Invalid("spike-factor must be > 1.0")
      }
      d
    }
    None => 3.0
  }
  let since_ts : Int64? = match since {
    Some(s) => Some(parse_ts_arg("since", s))
    None => None
  }
  let until_ts : Int64? = match until {
    Some(s) => Some(parse_ts_arg("until", s))
    None => None
  }
  let now = now_ms()
  let recent_end = match until_ts {
    Some(u) => u
    None => now
  }
  let recent_start = match since_ts {
    Some(s) => s
    None => recent_end - rec_ms
  }
  if recent_start < (0 : Int64) || recent_end <= recent_start {
    raise @io.IoError::Invalid("recent window is empty (check --since/--until)")
  }
  let base_end = recent_start
  let base_start = recent_start - base_ms
  let service_b : Bytes? = match service {
    Some(sv) => Some(@utf8.encode(sv))
    None => None
  }
  let level_names : Array[Bytes] = [
    b"level", b"severity", b"severity_text", b"lvl", b"loglevel", b"log.level",
  ]
  let service_names : Array[Bytes] = [
    b"service", b"service.name", b"svc", b"app",
  ]
  // 4.6 production guards: slot/guard + snapshot read, outside the writer lock.
  // Ensure the directory first: slot lookup on a missing path masquerades as
  // "too many concurrent queries" on a fresh inspection target.
  ignore(@backend_native.ensure_dir(dir))
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: query_timeout_ms(),
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  run_read_snapshot(dir, log => {
    // Accumulators per period.
    let base_min : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
    let rec_min : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
    let base_tpl : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
    let rec_tpl : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
    let base_hod : FixedArray[Int64] = FixedArray::make(24, 0)
    let rec_hod : FixedArray[Int64] = FixedArray::make(24, 0)
    let samples : @hashmap.HashMap[Bytes, Bytes] = @hashmap.HashMap::HashMap([])
    let mut base_total = 0
    let mut rec_total = 0
    let mut base_errors = 0
    let mut rec_errors = 0
    let mut aborted : String? = None
    for seg in log.segments {
      if aborted is Some(_) {
        break
      }
      if seg.record_count > 0 {
        // Pushdown: skip segments disjoint from [base_start, recent_end].
        if seg.max_ts < base_start {
          continue
        }
        if seg.min_ts > recent_end {
          continue
        }
      }
      qg.check(seg.size)
      let mut seen = 0
      seg.for_each(seg.base_offset, seg.next_offset, rec => {
        seen = seen + 1
        if seen % 512 == 0 {
          match qg.check_soft(0) {
            Some(m) => aborted = Some(m)
            None => ()
          }
        }
        if aborted is Some(_) {
          return
        }
        if !scope_allows_key(scope, rec.key) {
          return
        }
        let in_recent = rec.timestamp >= recent_start &&
          rec.timestamp <= recent_end
        let in_base = rec.timestamp >= base_start &&
          rec.timestamp < recent_start
        if !in_recent && !in_base {
          return
        }
        let fields = ctx_value_fields(rec.value)
        match service_b {
          Some(sb) => {
            let svc = match ctx_field_from_pairs(fields, service_names) {
              Some(s) => s
              None => rec.key
            }
            // Values compare verbatim (case-insensitive); the field-name
            // squash would merge checkout-api with checkout_api.
            if !ctx_bytes_eq_ci(svc, sb) && !ctx_bytes_eq_ci(rec.key, sb) {
              return
            }
          }
          None => ()
        }
        let level_v = ctx_field_from_pairs(fields, level_names)
        let is_err = match level_v {
          Some(l) => @core.level_rank(follow_lower_ascii(l)) >= 3
          None => match_needle(rec.value, b"error", true)
        }
        let hod = if rec.timestamp >= 0 {
          (rec.timestamp / (3600000 : Int64) % 24).to_int()
        } else {
          0
        }
        if in_recent {
          rec_total = rec_total + 1
          bump_string(rec_min, @core.format_utc(rec.timestamp, "minute"))
          if hod >= 0 && hod < 24 {
            rec_hod[hod] = rec_hod[hod] + 1
          }
          if is_err {
            rec_errors = rec_errors + 1
            let tpl = @core.normalize_log_template(
              anomaly_error_text(rec, fields),
            )
            bump_bytes(rec_tpl, tpl)
            match samples.get(tpl) {
              None => samples.set(tpl, rec.value)
              Some(_) => ()
            }
          }
        } else {
          base_total = base_total + 1
          bump_string(base_min, @core.format_utc(rec.timestamp, "minute"))
          if hod >= 0 && hod < 24 {
            base_hod[hod] = base_hod[hod] + 1
          }
          if is_err {
            base_errors = base_errors + 1
            bump_bytes(
              base_tpl,
              @core.normalize_log_template(anomaly_error_text(rec, fields)),
            )
          }
        }
      })
    }
    match aborted {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    // Detection 1: volume spikes in recent minute buckets.
    // Baseline minute distribution must include the quiet minutes. Counting
    // only the minutes that happened to carry a record made a sparse
    // baseline look flat: two records in two minutes gave mean=1, std=0 and
    // z=0 for every recent minute, so a 50-record burst in one minute was
    // never reported (NEW_PATTERN only fired when the message was new; the
    // same template stayed invisible). Empty minutes contribute their zero
    // to the mean and variance now, so a burst against a quiet baseline has
    // a real z-score.
    let base_minutes : Int64 = {
      let m = (base_end - base_start) / (60000 : Int64)
      if m < 1 {
        (1 : Int64)
      } else {
        m
      }
    }
    let base_n = base_minutes.to_double()
    let base_mean = base_total.to_double() / base_n
    let mut base_var : Double = 0.0
    for k in base_min.keys() {
      match base_min.get(k) {
        Some(c) => {
          let d = c.to_double() - base_mean
          base_var = base_var + d * d
        }
        None => ()
      }
    }
    let empty_minutes = base_n - base_min.length().to_double()
    if empty_minutes > 0.0 {
      base_var = base_var + empty_minutes * base_mean * base_mean
    }
    let base_std = if base_n > 1.0 {
      sqrt_double(base_var / (base_n - 1.0))
    } else {
      0.0
    }
    let spikes : Array[(String, Int32, Double)] = []
    for k in rec_min.keys() {
      match rec_min.get(k) {
        Some(c) => {
          let z = if base_std > 0.0 {
            (c.to_double() - base_mean) / base_std
          } else if base_mean > 0.0 {
            // A perfectly flat baseline (every minute the same count) has
            // sample std=0; without a floor every deviation would be
            // invisible. Counts are Poisson, so sqrt(mean) is the natural
            // scale: 5 vs a steady 1/minute gives z=4, 2 vs 1 gives z=1.
            (c.to_double() - base_mean) / sqrt_double(base_mean)
          } else {
            0.0
          }
          if z > sigma_v {
            spikes.push((k, c, z))
          }
        }
        None => ()
      }
    }
    // Stable chronological order (a burst should read top-to-bottom).
    spikes
    .mut_view()
    .sort_by(fn(a, b) { if a.0 < b.0 { -1 } else if a.0 > b.0 { 1 } else { 0 } })
    // Detection 2: new error patterns (in recent, absent from baseline).
    let news : Array[(Bytes, Int32)] = []
    for k in rec_tpl.keys() {
      match rec_tpl.get(k) {
        Some(c) =>
          if c >= min_cnt {
            match base_tpl.get(k) {
              Some(_) => ()
              None => news.push((k, c))
            }
          }
        None => ()
      }
    }
    news
    .mut_view()
    .sort_by(fn(a, b) {
      let d = b.1.compare(a.1)
      if d != 0 {
        d
      } else if a.0 < b.0 {
        -1
      } else if a.0 > b.0 {
        1
      } else {
        0
      }
    })
    // Detection 4: pattern spikes — an error template that already existed in
    // the baseline whose recent count exceeds the duration-normalized
    // baseline expectation by --spike-factor (and grows by at least
    // --min-count). Total-volume z-scores miss composition shifts (one
    // pattern 4x while another drops) and the diff detector only sees
    // templates absent from the baseline, so a 4x surge on a known error
    // used to go completely unreported. The normalization uses the ACTUAL
    // resolved window spans, not the --recent/--baseline parameters: with an
    // anchored `--since/--until` window (the M169 historical drill-down
    // shape) the resolved recent span is `recent_end - recent_start` while
    // the parameter stayed e.g. 3600s, so a 600s drill-down window over a
    // 4x-per-minute surge compared 40 records against an expected 60 — the
    // spike vanished. Unanchored runs resolve to the same numbers as before.
    let rec_span_ms = recent_end - recent_start
    let base_span_ms = base_end - base_start
    let pspikes : Array[(Bytes, Int32, Int32, Double, Double)] = []
    for k in rec_tpl.keys() {
      match rec_tpl.get(k) {
        Some(rc) =>
          if rc >= min_cnt {
            match base_tpl.get(k) {
              Some(bc) => {
                let expected = if base_span_ms > 0 {
                  bc.to_double() *
                  rec_span_ms.to_double() /
                  base_span_ms.to_double()
                } else {
                  0.0
                }
                let z = if expected > 0.0 {
                  (rc.to_double() - expected) / sqrt_double(expected)
                } else {
                  0.0
                }
                if rc.to_double() > expected * spike_factor_v &&
                  rc.to_double() - expected >= min_cnt.to_double() {
                  pspikes.push((k, rc, bc, expected, z))
                }
              }
              None => ()
            }
          }
        None => ()
      }
    }
    pspikes
    .mut_view()
    .sort_by(fn(a, b) {
      let d = b.4.compare(a.4)
      if d != 0 {
        d
      } else if a.0 < b.0 {
        -1
      } else if a.0 > b.0 {
        1
      } else {
        0
      }
    })
    // Detection 3: seasonal (hour-of-day) deviations.
    let base_days = if base_ms / (86400000 : Int64) > 0 {
      base_ms / (86400000 : Int64)
    } else {
      1
    }
    let seasonal : Array[(Int32, Int64, Double)] = []
    let mut h = 0
    while h < 24 {
      let bh = base_hod[h].to_double() / base_days.to_double()
      let rc = rec_hod[h].to_double()
      let z = if bh > 0.0 { (rc - bh) / sqrt_double(bh) } else { 0.0 }
      if z > sigma_v {
        seasonal.push((h, rec_hod[h], z))
      }
      h = h + 1
    }
    seasonal.mut_view().sort_by(fn(a, b) { a.0.compare(b.0) })
    let clip = fn(n : Int32) -> Int32 { if n > top_n { top_n } else { n } }
    if json {
      let mut s = "{\"dir\":\"" +
        json_escape_str(dir) +
        "\",\"generated_at\":" +
        now.to_string() +
        ",\"baseline_sec\":" +
        baseline_sec.to_string() +
        ",\"recent_sec\":" +
        recent_sec.to_string() +
        ",\"sigma\":" +
        sigma +
        ",\"window\":{\"baseline_start\":" +
        base_start.to_string() +
        ",\"baseline_end\":" +
        base_end.to_string() +
        ",\"recent_start\":" +
        recent_start.to_string() +
        ",\"recent_end\":" +
        recent_end.to_string() +
        "},\"counts\":{\"baseline_records\":" +
        base_total.to_string() +
        ",\"recent_records\":" +
        rec_total.to_string() +
        ",\"baseline_errors\":" +
        base_errors.to_string() +
        ",\"recent_errors\":" +
        rec_errors.to_string() +
        ",\"baseline_minute_buckets\":" +
        base_min.length().to_string() +
        ",\"baseline_minutes\":" +
        base_minutes.to_string() +
        ",\"baseline_days\":" +
        base_days.to_string() +
        "},\"volume_spikes\":["
      let mut first = true
      let sn = clip(spikes.length())
      for i2 in 0..<sn {
        if !first {
          s = s + ","
        }
        first = false
        s = s +
          "{\"window\":\"" +
          spikes[i2].0 +
          "\",\"count\":" +
          spikes[i2].1.to_string() +
          ",\"z\":" +
          spikes[i2].2.to_string() +
          "}"
      }
      s = s + "],\"new_patterns\":["
      first = true
      let nn = clip(news.length())
      for i2 in 0..<nn {
        if !first {
          s = s + ","
        }
        first = false
        s = s +
          "{\"template\":\"" +
          json_escape_str(bytes_to_string(news[i2].0)) +
          "\",\"count\":" +
          news[i2].1.to_string() +
          ",\"sample\":\"" +
          json_escape_str(
            bytes_to_string(
              match samples.get(news[i2].0) {
                Some(sv) => sv
                None => b""
              },
            ),
          ) +
          "\"}"
      }
      s = s + "],\"pattern_spikes\":["
      first = true
      let pn = clip(pspikes.length())
      for i2 in 0..<pn {
        if !first {
          s = s + ","
        }
        first = false
        s = s +
          "{\"template\":\"" +
          json_escape_str(bytes_to_string(pspikes[i2].0)) +
          "\",\"count\":" +
          pspikes[i2].1.to_string() +
          ",\"baseline\":" +
          pspikes[i2].2.to_string() +
          ",\"expected\":" +
          pspikes[i2].3.to_string() +
          ",\"z\":" +
          pspikes[i2].4.to_string() +
          ",\"sample\":\"" +
          json_escape_str(
            bytes_to_string(
              match samples.get(pspikes[i2].0) {
                Some(sv) => sv
                None => b""
              },
            ),
          ) +
          "\"}"
      }
      s = s + "],\"seasonal_deviations\":["
      first = true
      let sn2 = clip(seasonal.length())
      for i2 in 0..<sn2 {
        if !first {
          s = s + ","
        }
        first = false
        s = s +
          "{\"hour_utc\":" +
          seasonal[i2].0.to_string() +
          ",\"recent_count\":" +
          seasonal[i2].1.to_string() +
          ",\"z\":" +
          seasonal[i2].2.to_string() +
          "}"
      }
      s = s + "]}"
      println(s)
    } else {
      println(
        "=== anomalies: " +
        dir +
        " (baseline " +
        baseline_sec.to_string() +
        "s, recent " +
        recent_sec.to_string() +
        "s, sigma " +
        sigma +
        ") ===",
      )
      println(
        "window: baseline [" +
        @core.format_utc(base_start, "minute") +
        ", " +
        @core.format_utc(base_end, "minute") +
        ") recent [" +
        @core.format_utc(recent_start, "minute") +
        ", " +
        @core.format_utc(recent_end, "minute") +
        "]",
      )
      println(
        "counts: baseline " +
        base_total.to_string() +
        " records / " +
        base_errors.to_string() +
        " errors / " +
        base_min.length().to_string() +
        " minute buckets (" +
        base_minutes.to_string() +
        " baseline minutes); recent " +
        rec_total.to_string() +
        " records / " +
        rec_errors.to_string() +
        " errors",
      )
      println("volume spikes: " + spikes.length().to_string())
      let sn = clip(spikes.length())
      for i2 in 0..<sn {
        println(
          "  " +
          spikes[i2].0 +
          "  count=" +
          spikes[i2].1.to_string() +
          "  z=" +
          spikes[i2].2.to_string(),
        )
      }
      println("new error patterns: " + news.length().to_string())
      let nn = clip(news.length())
      for i2 in 0..<nn {
        let sample = match samples.get(news[i2].0) {
          Some(sv) => bytes_to_string(sv)
          None => ""
        }
        println(
          "  " +
          news[i2].1.to_string() +
          "x  " +
          bytes_to_string(news[i2].0) +
          "  | " +
          sample,
        )
      }
      println("pattern spikes: " + pspikes.length().to_string())
      let pn = clip(pspikes.length())
      for i2 in 0..<pn {
        let sample = match samples.get(pspikes[i2].0) {
          Some(sv) => bytes_to_string(sv)
          None => ""
        }
        println(
          "  " +
          pspikes[i2].1.to_string() +
          "x (baseline " +
          pspikes[i2].2.to_string() +
          ", expected " +
          pspikes[i2].3.to_string() +
          ", z=" +
          pspikes[i2].4.to_string() +
          ")  " +
          bytes_to_string(pspikes[i2].0) +
          "  | " +
          sample,
        )
      }
      println("seasonal deviations: " + seasonal.length().to_string())
      let sn2 = clip(seasonal.length())
      for i2 in 0..<sn2 {
        let bh = base_hod[seasonal[i2].0].to_double() / base_days.to_double()
        println(
          "  hour_utc=" +
          seasonal[i2].0.to_string() +
          "  recent=" +
          seasonal[i2].1.to_string() +
          "  baseline_mean=" +
          bh.to_string() +
          "  z=" +
          seasonal[i2].2.to_string(),
        )
      }
      if spikes.length() == 0 &&
        news.length() == 0 &&
        pspikes.length() == 0 &&
        seasonal.length() == 0 {
        println("no anomalies detected")
      }
      println(
        "(drill-down: --since/--until <ms> on anomalies/dashboard/query to re-run or inspect this window)",
      )
    }
  })
}

///|
/// Error clustering: normalize each matching line into a template (digit
/// runs, hex, quoted spans and `key=value` bare values replaced) and count
/// templates, so variable content collapses into message shapes — the same
/// shape with different hosts/ids/values merges into one cluster. `--match`
/// (default "error") selects lines (ASCII case-insensitive, key or value; an
/// empty string matches everything); JSON records whose level field ranks
/// error-or-higher (`err`/`error`/`fatal`/`critical`/...) always match, so
/// level words that do not contain the needle substring are not missed.
/// `--top N` prints the N most frequent
/// templates (default 20); `--min-count N` hides one-off long-tail clusters.
/// With `--stacks`, stack-frame lines are merged into the nearest preceding
/// non-frame line **regardless of `--match`** (frames rarely contain the
/// needle, and `panic:`-style headers do not contain it either): a matching
/// header becomes a counted cluster, a non-matching one stays an implicit
/// anchor emitted as a frames-only cluster; blank lines are transparent and
/// stray frames fall back to their own cluster. JSON records cluster by
/// their normalized `stack`/`stacktrace`/`exception` field (same stack with
/// different messages/ids collapses) or, without a stack field, by their
/// message — not the opaque whole-record template. Bounded by
/// `--since`/`--until` (default last 24h, `--since 0` for everything) with
/// segment pushdown; shares the 4.6 slot/guard and scans outside the writer
/// lock. `--json` emits `{mode, clusters, total, records}`; text output
/// reports the records count so the noise reduction is visible.

///|
/// True when the line is empty or whitespace-only. Stack traces often carry
/// blank separator lines; they must neither open a header nor break the
/// frame chain.
fn blank_line(v : Bytes) -> Bool {
  let n = v.length()
  let mut i = 0
  while i < n {
    let b = v.at(i).to_int()
    if b != 32 && b != 9 && b != 10 && b != 13 {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Cluster a JSON record: extract its `stack`/`stacktrace`/`exception` field,
/// message and level in one pass. With a stack, the record clusters by its
/// normalized stack (same stack + different messages/ids collapses) and
/// counts its frame lines. Without a stack, the record clusters by its
/// normalized message — the whole JSON used to normalize to the opaque
/// `{<str>:<str>,...}` template, merging every record into one cluster.
/// Returns `(cluster key, frame count, sample, level rank)` — the rank
/// (-1 when absent/unknown) lets the caller treat error-severity records as
/// matches even when their message lacks the needle substring (`FATAL`
/// /`critical`/`err` levels used to be missed by the default `--match
/// "error"`); `None` when the record is not JSON or carries neither stack
/// nor message.
fn cluster_json_record(value : Bytes) -> (Bytes, Int32, Bytes, Int32)? {
  // Field extraction goes through the shared @core.value_fields contract:
  // it flattens plain JSON objects AND container-wrapped bodies
  // (`2026-...Z stdout F {...}` — Docker/CRI/syslog wrappers are the
  // production shape, and the old first-byte `{` guard dropped them back to
  // the single-line template, where the whole JSON collapsed into
  // {<str>:<str>,...} and unrelated errors merged into one cluster), so the
  // wrapper form clusters by its message/stack like every other JSON
  // record. Non-JSON values yield no fields and fall through to None.
  let fields = @core.value_fields(value)
  if fields.length() == 0 {
    return None
  }
  let stack_names : Array[Bytes] = [
    b"stack", b"stacktrace", b"exception", b"exceptionstacktrace", b"errorstack",
    b"errstack",
  ]
  let mut msg : Bytes? = None
  let mut stack : Bytes? = None
  let mut lvl : Int32 = -1
  for pair in fields {
    if msg is None && @core.canonical_field(pair.0) == 5 {
      msg = Some(pair.1)
    }
    if lvl < 0 && @core.canonical_field(pair.0) == 1 {
      lvl = @core.level_rank(follow_lower_ascii(pair.1))
    }
    if stack is None {
      for name in stack_names {
        if ctx_name_eq(pair.0, name) {
          stack = Some(pair.1)
        }
      }
    }
  }
  let sample = match msg {
    Some(m) => m
    None => value
  }
  match stack {
    Some(s) => {
      if s.length() == 0 {
        return match msg {
          Some(m) => Some((@core.normalize_log_template(m), 0, m, lvl))
          None => None
        }
      }
      // Count frame lines; the exception-class header does not count.
      let mut frames : Int32 = 0
      let mut start = 0
      let mut i = 0
      while i <= s.length() {
        if i == s.length() || s.at(i).to_int() == 10 {
          if i > start && @core.is_stack_frame(@core.slice(s, start, i)) {
            frames = frames + 1
          }
          start = i + 1
        }
        i = i + 1
      }
      // Cluster key: strip carriage returns before normalization — a stack
      // arriving with \r\n separators (Windows containers) must cluster with
      // the \n form of the same stack; the raw \r survives into the
      // normalized template and split one stack into two clusters (5.2
      // fourth round). Frame counting above already tolerates the suffix.
      let key = @buffer.Buffer::Buffer()
      let mut k = 0
      while k < s.length() {
        let c = s.at(k).to_int()
        if c != 13 {
          key.write_byte(s.at(k))
        }
        k = k + 1
      }
      Some((@core.normalize_log_template(key.to_bytes()), frames, sample, lvl))
    }
    None =>
      match msg {
        Some(m) =>
          if m.length() > 0 {
            Some((@core.normalize_log_template(m), 0, m, lvl))
          } else {
            None
          }
        None =>
          // No message slot, but the record still carried fields (KV error
          // records like `level=err code=42 ...`): the level verdict must
          // survive, or the level-based pass drops the record entirely —
          // M203's level exemption only ever worked for records that
          // happened to have a message slot. sample falls back to the raw
          // value; records without any level evidence stay None and keep the
          // single-line template path.
          if lvl >= 0 {
            Some((@core.normalize_log_template(value), 0, value, lvl))
          } else {
            None
          }
      }
  }
}

///|
/// Skip leading spaces/tabs (stack lines are indented differently across
/// runtimes).
fn cluster_skip_ws(v : Bytes) -> Int32 {
  let n = v.length()
  let mut i = 0
  while i < n {
    let c = v.at(i).to_int()
    if c == 32 || c == 9 {
      i = i + 1
    } else {
      break
    }
  }
  i
}

///|
fn cluster_digit_at(v : Bytes, pos : Int32) -> Bool {
  if pos >= v.length() {
    return false
  }
  let c = v.at(pos).to_int()
  c >= 48 && c <= 57
}

///|
/// ASCII case-insensitive prefix compare at `pos`.
fn cluster_ci_eq_at(v : Bytes, pos : Int32, w : Bytes) -> Bool {
  if pos < 0 || pos + w.length() > v.length() {
    return false
  }
  let mut k = 0
  while k < w.length() {
    let a = v.at(pos + k).to_int()
    let b = w.at(k).to_int()
    let la = if a >= 65 && a <= 90 { a + 32 } else { a }
    let lb = if b >= 65 && b <= 90 { b + 32 } else { b }
    if la != lb {
      return false
    }
    k = k + 1
  }
  true
}

///|
/// A word surrounded by log separators, case-insensitively. Requiring a
/// boundary keeps `ValueError` (an exception tail) from looking like the
/// level word `error`.
fn cluster_has_spaced_word_ci(v : Bytes, w : Bytes) -> Bool {
  let n = v.length()
  let wl = w.length()
  let mut k = 0
  while k + wl <= n {
    if cluster_ci_eq_at(v, k, w) {
      let before_ok = k == 0 ||
        ({
          let c = v.at(k - 1).to_int()
          c == 32 || c == 58 || c == 91 || c == 93 || c == 44
        })
      let after = k + wl
      let after_ok = after == n ||
        ({
          let c = v.at(after).to_int()
          c == 32 || c == 58 || c == 91 || c == 93 || c == 44
        })
      if before_ok && after_ok {
        return true
      }
    }
    k = k + 1
  }
  false
}

///|
/// Header that opens a multi-line stack whose remaining lines are not all
/// shaped as frames: Python prints the exception class last (`ValueError:
/// ...`) and Go prints address-less frames (`main.main()`). Once open, a
/// non-frame line continues the same cluster until a real log header arrives.
fn cluster_stack_header(value : Bytes) -> Bool {
  let s = cluster_skip_ws(value)
  cluster_ci_eq_at(value, s, b"traceback (most recent call last)") ||
  cluster_ci_eq_at(value, s, b"panic:") ||
  cluster_ci_eq_at(value, s, b"fatal python error:") ||
  cluster_ci_eq_at(value, s, b"exception in thread ")
}

///|
/// A new log record header (date/time prefix or level word) ends an open
/// stack. Continuation lines do not look like this, so they join the stack
/// instead of splitting it into a second cluster.
fn cluster_log_header(value : Bytes) -> Bool {
  let s = cluster_skip_ws(value)
  let n = value.length()
  if s + 5 <= n &&
    cluster_digit_at(value, s) &&
    cluster_digit_at(value, s + 1) &&
    cluster_digit_at(value, s + 2) &&
    cluster_digit_at(value, s + 3) &&
    value.at(s + 4).to_int() == 45 {
    return true
  }
  if s + 9 <= n &&
    cluster_digit_at(value, s) &&
    cluster_digit_at(value, s + 1) &&
    value.at(s + 2).to_int() == 58 &&
    cluster_digit_at(value, s + 3) &&
    cluster_digit_at(value, s + 4) &&
    value.at(s + 5).to_int() == 58 &&
    cluster_digit_at(value, s + 6) &&
    cluster_digit_at(value, s + 7) {
    return true
  }
  let levels : Array[Bytes] = [
    b"error", b"warn", b"warning", b"info", b"debug", b"fatal", b"critical", b"trace",
  ]
  for w in levels {
    if cluster_ci_eq_at(value, s, w) {
      let e = s + w.length()
      if e >= n {
        return true
      }
      let c = value.at(e).to_int()
      if c == 32 || c == 58 || c == 91 || c == 93 || c == 44 || c == 45 {
        return true
      }
    }
  }
  for w in levels {
    if cluster_has_spaced_word_ci(value, w) {
      return true
    }
  }
  false
}

///|
fn cmd_cluster(
  dir : String,
  match_text : String?,
  top : String?,
  stacks : Bool,
  json : Bool,
  since : String?,
  until : String?,
  min_count : String?,
  require_time : Bool,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  let top_n = match top {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid top count: " + s)
      }
    None => 20
  }
  if top_n <= 0 {
    // Same refusal as aggregate/dashboard: a negative --top silently showed
    // zero buckets instead of failing the parameter error it is (5.1 fourth
    // round).
    raise @io.IoError::Invalid("top must be positive")
  }
  let min_n = match min_count {
    Some(s) => {
      let v = @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid min-count: " + s)
      }
      if v < 1 {
        1
      } else {
        v
      }
    }
    None => 1
  }
  let needle = @utf8.encode(
    match match_text {
      Some(s) => s
      None => "error"
    },
  )
  // Time scoping + guards (5.2): same window/pushdown/slot/guard template
  // as query/search/aggregate; clustering scans outside the writer lock.
  let (clu_lo, clu_hi) = resolve_time_window(
    "cluster", since, until, require_time, json,
  )
  let since_ts : Int64? = Some(clu_lo)
  let until_ts : Int64? = Some(clu_hi)
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: query_timeout_ms(),
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  match (since_ts, until_ts) {
    (Some(lo), Some(hi)) => assert_time_window("cluster", lo, hi)
    _ => ()
  }
  let counts : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
  let frames : @hashmap.HashMap[Bytes, Int32] = @hashmap.HashMap::HashMap([])
  let samples : @hashmap.HashMap[Bytes, Bytes] = @hashmap.HashMap::HashMap([])
  run_read_snapshot(dir, log => {
    let mut current : Bytes? = None
    let mut last_head : Bytes? = None
    // True after a Traceback/panic header: the following non-frame lines are
    // part of the same stack (Python's exception tail, Go's address-less
    // frames) and must not open a second cluster.
    let mut stack_open = false
    let mut abort_msg : String? = None
    for seg in log.segments {
      if abort_msg is Some(_) {
        break
      }
      if seg.record_count > 0 {
        match since_ts {
          Some(t) => if seg.max_ts < t { continue }
          None => ()
        }
        match until_ts {
          Some(t) => if seg.min_ts > t { continue }
          None => ()
        }
      }
      qg.check(seg.size)
      let mut seen = 0
      seg.for_each(seg.base_offset, seg.next_offset, rec => {
        seen = seen + 1
        if seen % 512 == 0 {
          match qg.check_soft(0) {
            Some(m) => abort_msg = Some(m)
            None => ()
          }
        }
        if abort_msg is Some(_) {
          return
        }
        if !scope_allows_key(scope, rec.key) {
          return
        }
        let mut in_time = true
        match since_ts {
          Some(t) => if rec.timestamp < t { in_time = false }
          None => ()
        }
        match until_ts {
          Some(t) => if rec.timestamp > t { in_time = false }
          None => ()
        }
        if !in_time {
          return
        }
        let jrec = cluster_json_record(rec.value)
        // Needle substring still matches (key/value, case-insensitive); JSON
        // records with an error-or-higher level field count as errors even
        // when the message lacks the needle (`FATAL`/`critical`/`err` used
        // to be missed by the default `--match "error"`).
        let lvl = match jrec {
          Some((_, _, _, r)) => r
          None => -1
        }
        let pass = match_needle(rec.key, needle, true) ||
          match_needle(rec.value, needle, true) ||
          lvl >= 3
        if stacks {
          // JSON records carry their stack inline: cluster by the normalized
          // stack (same stack + different messages/ids collapses) and count
          // the frame lines inside that record.
          match jrec {
            Some((tpl, fr, sample, _)) => {
              // A JSON record carries its own stack: any open line-mode
              // stack ended at this record.
              stack_open = false
              if pass {
                bump_bytes(counts, tpl)
                let prev = match frames.get(tpl) {
                  Some(v) => v
                  None => 0
                }
                if fr > 0 {
                  frames.set(tpl, prev + fr)
                }
                match samples.get(tpl) {
                  None => samples.set(tpl, sample)
                  Some(_) => ()
                }
              } else {
                current = None
              }
            }
            None =>
              // Frames merge into the nearest preceding non-frame line even
              // when neither the frame nor that header contains the needle
              // (the default "error" filter used to drop every frame, and
              // `panic:`-style headers used to strand their frames): a
              // matching header becomes a counted error cluster, a
              // non-matching one stays an implicit anchor (frames counted,
              // emitted as a frames-only cluster), blank lines are
              // transparent, and truly stray frames fall back to their own
              // cluster.
              if blank_line(rec.value) {
                stack_open = false
                return
              } else if @core.is_stack_frame(rec.value) {
                match current {
                  Some(k) => {
                    bump_bytes(frames, k)
                    if counts.get(k) is None && samples.get(k) is None {
                      match last_head {
                        Some(h) => samples.set(k, h)
                        None => ()
                      }
                    }
                  }
                  None =>
                    bump_bytes(counts, @core.normalize_log_template(rec.value))
                }
              } else if stack_open &&
                !cluster_log_header(rec.value) &&
                !cluster_stack_header(rec.value) {
                // Continuation of the open stack: Python prints `ValueError:
                // ...` after its frames and Go prints `main.main()`, neither
                // of which looks like a frame. Before this, each opened a new
                // header cluster and the same stack landed in two or three
                // clusters. A matching tail counts as the error record; an
                // address-less frame adds to the frame total.
                match current {
                  Some(k) =>
                    if pass {
                      bump_bytes(counts, k)
                      match samples.get(k) {
                        None => samples.set(k, rec.value)
                        Some(_) => ()
                      }
                    } else {
                      bump_bytes(frames, k)
                      if counts.get(k) is None && samples.get(k) is None {
                        match last_head {
                          Some(h) => samples.set(k, h)
                          None => ()
                        }
                      }
                    }
                  None => ()
                }
              } else {
                let tpl = @core.normalize_log_template(rec.value)
                if pass {
                  bump_bytes(counts, tpl)
                }
                current = Some(tpl)
                last_head = Some(rec.value)
                stack_open = cluster_stack_header(rec.value)
                if pass {
                  match samples.get(tpl) {
                    None => samples.set(tpl, rec.value)
                    Some(_) => ()
                  }
                }
              }
          }
        } else if pass {
          match jrec {
            Some((tpl, _, _, _)) => bump_bytes(counts, tpl)
            None => bump_bytes(counts, @core.normalize_log_template(rec.value))
          }
        }
      })
    }
    match abort_msg {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
  })
  let items : Array[(Bytes, Int32)] = []
  let mut records = 0
  for k in counts.keys() {
    match counts.get(k) {
      Some(c) => {
        records = records + c
        if c >= min_n {
          items.push((k, c))
        }
      }
      None => ()
    }
  }
  let mut total = counts.length()
  if stacks {
    // Implicit anchors: headers that matched no needle but carry merged
    // frames (`panic:`-style headers). They contribute no records but the
    // stack is real signal — always emit them, outside --min-count.
    let extra : Array[(Bytes, Int32)] = []
    for k in frames.keys() {
      if counts.get(k) is None {
        extra.push((k, 0))
      }
    }
    total = total + extra.length()
    for e in extra {
      items.push(e)
    }
  }
  let shown = top_counts(items, top_n)
  if json {
    let mut s = if stacks {
      "{\"mode\":\"stacks\",\"clusters\":["
    } else {
      "{\"mode\":\"templates\",\"clusters\":["
    }
    let mut first = true
    for item in shown {
      if !first {
        s = s + ","
      }
      first = false
      s = s +
        "{\"count\":" +
        item.1.to_string() +
        ",\"template\":\"" +
        json_escape_str(bytes_to_string(item.0)) +
        "\""
      if stacks {
        let fr = match frames.get(item.0) {
          Some(f) => f
          None => 0
        }
        let sample = match samples.get(item.0) {
          Some(sv) => sv
          None => b""
        }
        s = s +
          ",\"frames\":" +
          fr.to_string() +
          ",\"sample\":\"" +
          json_escape_str(bytes_to_string(sample)) +
          "\""
      }
      s = s + "}"
    }
    s = s +
      "],\"total\":" +
      total.to_string() +
      ",\"records\":" +
      records.to_string() +
      "}"
    println(s)
  } else if stacks {
    println("count  frames  template  | sample")
    for item in shown {
      let fr = match frames.get(item.0) {
        Some(f) => f
        None => 0
      }
      let sample = match samples.get(item.0) {
        Some(sv) => bytes_to_string(sv)
        None => ""
      }
      println(
        item.1.to_string() +
        "  " +
        fr.to_string() +
        "  " +
        bytes_to_string(item.0) +
        "  | " +
        sample,
      )
    }
    println(
      "(" +
      shown.length().to_string() +
      " clusters from " +
      records.to_string() +
      " records)",
    )
  } else {
    println("count  template")
    for item in shown {
      println(item.1.to_string() + "  " + bytes_to_string(item.0))
    }
    println(
      "(" +
      shown.length().to_string() +
      " templates from " +
      records.to_string() +
      " records)",
    )
  }
}

///|
/// Trend histogram: count records per time bucket and print a text bar chart
/// in chronological order. `--bucket minute|hour|day` (default hour) selects
/// UTC granularity; `--match <text>` filters records (ASCII case-insensitive,
/// key or value); `--width N` sets the longest bar width (default 40).
/// Bounded by `--since`/`--until` (default last 24h, `--since 0` for
/// everything) with segment min_ts/max_ts pushdown; shares the 4.6 guards and
/// scans outside the writer lock.
fn cmd_trend(
  dir : String,
  bucket : String,
  match_text : String?,
  width : String?,
  since : String?,
  until : String?,
  json : Bool,
  level_min : String?,
  service : String?,
  require_time : Bool,
) -> Unit raise @io.IoError {
  let scope = active_scope(dir)
  if bucket != "minute" && bucket != "hour" && bucket != "day" {
    raise @io.IoError::Invalid(
      "invalid bucket: " + bucket + " (minute|hour|day)",
    )
  }
  let bar_width = match width {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid width: " + s)
      }
    None => 40
  }
  let needle : Bytes? = match match_text {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  let service_b : Bytes? = match service {
    Some(sv) => Some(@utf8.encode(sv))
    None => None
  }
  let min_rank : Int32? = match level_min {
    Some(l) => {
      let r = @core.level_rank(@utf8.encode(l))
      if r < 0 {
        raise @io.IoError::Invalid("invalid level: " + l)
      }
      Some(r)
    }
    None => None
  }
  // Time scoping and guards (5.1): the histogram is bounded by the same
  // default window as query/search and pushed down to segment min_ts/max_ts;
  // it also shares the 4.6 slot/guard and scans outside the writer lock.
  let (tr_lo, tr_hi) = resolve_time_window(
    "trend", since, until, require_time, json,
  )
  let since_ts : Int64? = Some(tr_lo)
  let until_ts : Int64? = Some(tr_hi)
  acquire_query_slot(dir)
  acquire_tenant_query_quota(dir)
  let qg : QueryGuard = {
    t0: now_ms(),
    timeout: query_timeout_ms(),
    budget: max_scan_bytes(),
    scanned: 0,
    segs: 0,
  }
  run_read_snapshot(dir, log => {
    let counts : @hashmap.HashMap[Int64, Int32] = @hashmap.HashMap::HashMap([])
    let mut abort_msg : String? = None
    let mut seen_recs : Int64 = 0
    for seg in log.segments {
      if abort_msg is Some(_) {
        break
      }
      if seg.record_count > 0 {
        match since_ts {
          Some(t) => if seg.max_ts < t { continue }
          None => ()
        }
        match until_ts {
          Some(t) => if seg.min_ts > t { continue }
          None => ()
        }
      }
      qg.check(seg.size)
      let mut seen = 0
      seg.for_each(seg.base_offset, seg.next_offset, rec => {
        seen = seen + 1
        if seen % 512 == 0 {
          match qg.check_soft(0) {
            Some(m) => abort_msg = Some(m)
            None => ()
          }
        }
        if abort_msg is Some(_) {
          return
        }
        if !scope_allows_key(scope, rec.key) {
          return
        }
        let mut in_time = true
        match since_ts {
          Some(t) => if rec.timestamp < t { in_time = false }
          None => ()
        }
        match until_ts {
          Some(t) => if rec.timestamp > t { in_time = false }
          None => ()
        }
        if !in_time {
          return
        }
        let mut pass = match needle {
          Some(n) =>
            match_needle(rec.key, n, true) || match_needle(rec.value, n, true)
          None => true
        }
        if pass {
          // Structured filters (5.1 parity with follow/query): --service
          // matches the record key or the flattened service field,
          // --level-min needs a known severity (JSON and KV values alike).
          let needs_fields = service_b is Some(_) || min_rank is Some(_)
          if needs_fields {
            let sf = @core.schema_from_fields(
              ctx_value_fields(rec.value),
              (0 : Int64),
            )
            match service_b {
              Some(sb) => {
                let mut sm = ctx_bytes_eq_ci(rec.key, sb)
                if !sm {
                  sm = match sf.service {
                    Some(sv) => ctx_bytes_eq_ci(sv, sb)
                    None => false
                  }
                }
                if !sm {
                  pass = false
                }
              }
              None => ()
            }
            if pass {
              match min_rank {
                Some(r) => {
                  let lr = match sf.level {
                    Some(l) => @core.level_rank(follow_lower_ascii(l))
                    None => -1
                  }
                  if lr < 0 || lr < r {
                    pass = false
                  }
                }
                None => ()
              }
            }
          }
        }
        if pass {
          seen_recs = seen_recs + 1
          bump_i64(counts, trend_bucket_start(rec.timestamp, bucket))
        }
      })
    }
    match abort_msg {
      Some(m) => raise @io.IoError::Invalid(m)
      None => ()
    }
    let keys : Array[Int64] = []
    for k in counts.keys() {
      keys.push(k)
    }
    keys.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    let mut max_count : Int32 = 0
    for k in keys {
      match counts.get(k) {
        Some(c) => if c > max_count { max_count = c }
        None => ()
      }
    }
    if json {
      let mut s = "{\"bucket\":\"" +
        bucket +
        "\",\"total\":" +
        seen_recs.to_string() +
        ",\"buckets\":["
      let mut first = true
      for k in keys {
        match counts.get(k) {
          Some(c) => {
            if !first {
              s = s + ","
            }
            first = false
            s = s +
              "{\"label\":\"" +
              json_escape_str(@core.format_utc(k, bucket)) +
              "\",\"count\":" +
              c.to_string() +
              "}"
          }
          None => ()
        }
      }
      s = s + "],\"bucket_count\":" + keys.length().to_string() + "}"
      println(s)
    } else {
      for k in keys {
        match counts.get(k) {
          Some(c) => {
            let bars = if max_count > 0 { c * bar_width / max_count } else { 0 }
            let bar = StringBuilder()
            let mut i = 0
            while i < bars {
              bar.write_string("█")
              i = i + 1
            }
            println(
              @core.format_utc(k, bucket) +
              "  " +
              bar.to_string() +
              " " +
              c.to_string(),
            )
          }
          None => ()
        }
      }
      println(
        "(max " +
        max_count.to_string() +
        ", " +
        keys.length().to_string() +
        " buckets)",
      )
    }
  })
}

///|
/// Newton's method square root (no math library dependency).
fn sqrt_double(x : Double) -> Double {
  if x <= 0.0 {
    return 0.0
  }
  let mut r = x
  let mut i = 0
  while i < 32 {
    r = 0.5 * (r + x / r)
    i = i + 1
  }
  r
}

///|
fn abs_double(v : Double) -> Double {
  if v < 0.0 {
    -v
  } else {
    v
  }
}

///|
/// Whether a robot webhook response carries `"errcode":0`. DingTalk and WeCom
/// answer HTTP 200 even for an invalid token or a throttled robot, with the
/// failure only in the JSON body; curl -f alone reported those as delivered.
fn notify_errcode_zero(body : Bytes) -> Bool {
  let fields = @core.json_object_fields(body) catch { _ => return false }
  for pair in fields {
    if ctx_bytes_eq_ci(pair.0, b"errcode") {
      return pair.1 == b"0"
    }
  }
  false
}

///|
/// POST one robot payload and verify both the transport (curl -f) and the
/// body-level errcode. The response is captured to a temp file because
/// run_command only exposes the exit code and stdout must stay clean for
/// --json callers.
fn notify_robot_post(payload : String, url : String, channel : String) -> Bool {
  let resp = "/tmp/moonlog_notify_" +
    channel +
    "." +
    now_ms().to_string() +
    ".json"
  let cmd = "curl -s -f -m 5 -o " +
    @core.shell_quote(resp) +
    " -X POST -H 'Content-Type: application/json' --data " +
    @core.shell_quote(payload) +
    " " +
    @core.shell_quote(url)
  let rc = @backend_native.run_command(cmd)
  let mut ok = rc == 0
  if ok {
    ok = notify_errcode_zero(@backend_native.read_file(resp))
  }
  ignore(@backend_native.remove_file(resp))
  ok
}

///|
/// Deliver an alert event to the configured external channels: append it as a
/// JSON line to `--notify-file` and/or POST it to `--webhook` via curl. The
/// caller prints the human-readable line itself. With `notify_dry` nothing is
/// delivered — a dry-run event describes the payload instead (previously
/// `--notify-dry-run` only covered the 5.4 fan-out channels and the webhook
/// was still POSTed for real). curl runs with `-f`, so an HTTP-level failure
/// (4xx/5xx) counts as a delivery failure — the bare exit code only saw
/// transport errors and reported unreachable endpoints as success.
fn dispatch_notification(
  event_json : String,
  notify_file : String?,
  webhook : String?,
  notify_dry : Bool,
  json : Bool,
) -> Int32 raise @io.IoError {
  if notify_dry {
    match webhook {
      Some(url) =>
        if json {
          println(
            "{\"kind\":\"dry-run\",\"channel\":\"webhook\",\"url\":\"" +
            json_escape_str(url) +
            "\",\"payload\":" +
            event_json +
            "}",
          )
        } else {
          println("[dry-run] webhook POST " + event_json + " -> " + url)
        }
      None => ()
    }
    match notify_file {
      Some(path) =>
        if json {
          println(
            "{\"kind\":\"dry-run\",\"channel\":\"notify-file\",\"path\":\"" +
            json_escape_str(path) +
            "\"}",
          )
        } else {
          println("[dry-run] notify-file append -> " + path)
        }
      None => ()
    }
    return 0
  }
  let mut failures : Int32 = 0
  match notify_file {
    Some(path) =>
      // O_APPEND: two watch processes writing the same notify file must not
      // overwrite each other's events (read+rewrite lost concurrent appends).
      @backend_native.append_file(path, @utf8.encode(event_json + "\n")) catch {
        _ => failures = failures + 1
      }
    None => ()
  }
  match webhook {
    Some(url) => {
      let cmd = "curl -s -f -m 5 -o /dev/null -X POST -H 'Content-Type: application/json' --data " +
        @core.shell_quote(event_json) +
        " " +
        @core.shell_quote(url)
      let rc = @backend_native.run_command(cmd)
      if rc != 0 {
        failures = failures + 1
      }
    }
    None => ()
  }
  failures
}

///|
/// Fan a firing/resolved/escalated notification out to the extra channels
/// of 5.4: DingTalk and WeCom robot webhooks (their msgtype envelopes) and
/// e-mail via curl SMTP (an .eml temp file + --mail-from/--mail-rcpt/-T).
/// With `notify_dry` the delivery commands are printed instead of executed,
/// so the assembly can be verified without reaching the network; under
/// `--json` dry-run output is a JSON event (stdout stays parseable).
/// Returns the number of delivery failures (0 = every channel accepted it),
/// so the caller can expose notification reachability in its summary.
fn notify_extra(
  summary : String,
  dingtalk : String?,
  wecom : String?,
  email_to : String?,
  smtp_url : String?,
  notify_dry : Bool,
  json : Bool,
) -> Int32 raise @io.IoError {
  let mut failures : Int32 = 0
  // Header-injection guard: the recipient lands verbatim in the `To:` mail
  // header, so a value carrying CR/LF (`a@b.c\nBcc: evil@x`) would smuggle
  // extra headers into the outgoing mail body. The curl --mail-rcpt uses the
  // same string, so both must be a clean single-line address. URLs are
  // shell-quoted and therefore not injectable, but a newline in one is still
  // a mistake worth refusing loudly.
  for (label, v) in [("email", email_to), ("smtp-url", smtp_url)] {
    match v {
      Some(t) =>
        if @core.bytes_contains(@utf8.encode(t), b"\n") ||
          @core.bytes_contains(@utf8.encode(t), b"\r") {
          raise @io.IoError::Invalid(
            label + " must not contain newlines (header injection)",
          )
        }
      None => ()
    }
  }
  match dingtalk {
    Some(url) => {
      let payload = "{\"msgtype\":\"text\",\"text\":{\"content\":\"" +
        json_escape_str(summary) +
        "\"}}"
      if notify_dry {
        if json {
          println(
            "{\"kind\":\"dry-run\",\"channel\":\"dingtalk\",\"url\":\"" +
            json_escape_str(url) +
            "\",\"payload\":" +
            payload +
            "}",
          )
        } else {
          println("[dry-run] dingtalk --data " + payload + " -> " + url)
        }
      } else if !notify_robot_post(payload, url, "dingtalk") {
        failures = failures + 1
      }
    }
    None => ()
  }
  match wecom {
    Some(url) => {
      let payload = "{\"msgtype\":\"text\",\"content\":{\"content\":\"" +
        json_escape_str(summary) +
        "\"}}"
      if notify_dry {
        if json {
          println(
            "{\"kind\":\"dry-run\",\"channel\":\"wecom\",\"url\":\"" +
            json_escape_str(url) +
            "\",\"payload\":" +
            payload +
            "}",
          )
        } else {
          println("[dry-run] wecom --data " + payload + " -> " + url)
        }
      } else if !notify_robot_post(payload, url, "wecom") {
        failures = failures + 1
      }
    }
    None => ()
  }
  match email_to {
    Some(to) =>
      match smtp_url {
        Some(smtp) => {
          let eml = "/tmp/moonlog_mail." + now_ms().to_string() + ".eml"
          let mail = "Subject: moonlog alert\nFrom: moonlog@localhost\nTo: " +
            to +
            "\n\n" +
            summary +
            "\n"
          let cmd = "curl -s -m 10 " +
            @core.shell_quote(smtp) +
            " --mail-from moonlog@localhost --mail-rcpt " +
            @core.shell_quote(to) +
            " -T " +
            @core.shell_quote(eml)
          if notify_dry {
            if json {
              println(
                "{\"kind\":\"dry-run\",\"channel\":\"email\",\"command\":\"" +
                json_escape_str(cmd) +
                "\"}",
              )
            } else {
              println("[dry-run] email " + cmd)
            }
          } else {
            @backend_native.write_file(eml, @utf8.encode(mail))
            let rc = @backend_native.run_command(cmd)
            // The .eml carries the alert body; leaving one per notification
            // leaked a file (and its content) into /tmp on every alert.
            ignore(@backend_native.remove_file(eml))
            if rc != 0 {
              failures = failures + 1
            }
          }
        }
        None => raise @io.IoError::Invalid("--email requires --smtp-url")
      }
    None => ()
  }
  failures
}

///|
/// Threshold alerting: count records matching `--match` per UTC window and
/// alert on every window whose count exceeds `--threshold`. Alerts print to
/// stdout and may additionally be delivered to `--notify-file` (JSON lines)
/// and `--webhook` (curl POST). `--json` prints the alert events as JSON.
fn cmd_alert(
  dir : String,
  match_text : String,
  threshold : String,
  window : String,
  notify_file : String?,
  webhook : String?,
  json : Bool,
) -> Unit raise @io.IoError {
  if window != "minute" && window != "hour" && window != "day" {
    raise @io.IoError::Invalid(
      "invalid window: " + window + " (minute|hour|day)",
    )
  }
  let threshold_n = @string.parse_int(threshold) catch {
    _ => raise @io.IoError::Invalid("invalid threshold: " + threshold)
  }
  if threshold_n < 0 {
    // A negative threshold is satisfied by every bucket (c > -1), so a typo
    // turns the one-shot alert into a burst for every matching window. 0
    // keeps its "any match" meaning for this per-bucket command.
    raise @io.IoError::Invalid(
      "threshold must be >= 0: " + threshold_n.to_string(),
    )
  }
  let needle = @utf8.encode(match_text)
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let counts : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      if match_needle(rec.key, needle, true) ||
        match_needle(rec.value, needle, true) {
        bump_string(counts, @core.format_utc(rec.timestamp, window))
      }
      true
    })
    let labels : Array[String] = []
    for k in counts.keys() {
      labels.push(k)
    }
    labels.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    let mut alerts = 0
    for label in labels {
      let c = match counts.get(label) {
        Some(c) => c
        None => 0
      }
      if c > threshold_n {
        alerts = alerts + 1
        let event = "{\"kind\":\"threshold\",\"rule\":\"" +
          json_escape_str(match_text) +
          "\",\"window\":\"" +
          label +
          "\",\"count\":" +
          c.to_string() +
          ",\"threshold\":" +
          threshold_n.to_string() +
          "}"
        if json {
          println(event)
        } else {
          println(
            "ALERT " +
            label +
            " count=" +
            c.to_string() +
            " threshold=" +
            threshold_n.to_string(),
          )
        }
        ignore(dispatch_notification(event, notify_file, webhook, false, json))
      }
    }
    if json {
      // stdout must stay parseable in --json mode: the text footer used to
      // break line-by-line JSON consumers.
      println(
        "{\"kind\":\"summary\",\"windows\":" +
        labels.length().to_string() +
        ",\"alerts\":" +
        alerts.to_string() +
        "}",
      )
    } else {
      println(
        "(windows " +
        labels.length().to_string() +
        ", alerts " +
        alerts.to_string() +
        ")",
      )
    }
    close_log(log)
  })
}

///|
/// Sliding-window threshold watch (5.3): continuously pull new records and
/// evaluate the trailing `--window-sec S` window every `--every <ms>` (default
/// 1000); fresh records trigger an immediate re-evaluation, so an alert fires
/// within a processing round. Two metric shapes: count mode (`--match <text>
/// --threshold N` — matching records in the window) and metric mode
/// (`--metric <field> --metric-threshold <v>` — average of the numeric field
/// over the window). Field filters and metrics read JSON values as well as
/// `k=v` (2.1 flattening); `--level-min` accepts either case and `--service`
/// matches the record key or the unified-schema service field. A
/// firing/resolved state machine keeps the alarm quiet: entering the
/// violation emits one ALERT, staying violated emits nothing, falling back
/// emits one RESOLVED — `--resolve-after N` (default 1) further requires N
/// consecutive calm evaluations and `--min-samples N` (default 1) ignores
/// windows with too few metric samples, so spikes/flapping cannot storm.
/// Events are flushed immediately (pipes/redirects see alerts in real time),
/// SIGTERM/SIGINT exits cooperatively with a summary, and `--json` keeps
/// stdout pure JSON (events and the closing summary).
/// `--once` performs a single pull+evaluate pass (for scripts and tests).
/// `--snooze-until <epoch_ms>` suppresses external delivery until that time
/// (maintenance window): transitions are still emitted/audited with
/// `"suppressed":true`, but no webhook/robot/e-mail/notify-file is contacted.
/// The closing summary reports `notified`, `notify_failures` and
/// `suppressed`, so delivery reachability is observable instead of being
/// buried in stdout warnings.
fn cmd_watch(
  dir : String,
  match_text : String,
  threshold : String,
  window_sec : String,
  metric : String?,
  metric_threshold : String?,
  metric_stat_s : String?,
  buffer_max_s : String?,
  level_min : String?,
  service : String?,
  every_ms : String?,
  notify_file : String?,
  webhook : String?,
  dingtalk : String?,
  wecom : String?,
  email_to : String?,
  smtp_url : String?,
  escalate_sec : String?,
  notify_dry : Bool,
  json : Bool,
  once : Bool,
  min_samples_s : String?,
  resolve_after_s : String?,
  snooze_until_s : String?,
  realert_sec_s : String?,
) -> Unit raise @io.IoError {
  // 6.2 tenant concurrency quota: a resident watch re-evaluates every second
  // (5.3) and buffers a whole window in memory, so it must count against the
  // role's query-concurrent slots like the rest of the query entry points.
  acquire_tenant_query_quota(dir)
  let scope = active_scope(dir)
  let threshold_n = @string.parse_int(threshold) catch {
    _ => raise @io.IoError::Invalid("invalid threshold: " + threshold)
  }
  if threshold_n < 1 {
    // A zero or negative count threshold is satisfied by an empty window
    // (count >= threshold is always true), so the watch fires every single
    // evaluation — the "alarm storm" the state machine exists to prevent,
    // caused by a typo instead of real data.
    raise @io.IoError::Invalid(
      "threshold must be >= 1: " + threshold_n.to_string(),
    )
  }
  // Metric statistic: avg smooths spikes away (2 slow requests among 20
  // fast ones stay under an avg threshold) — max/p95 surface them.
  let metric_stat : String = match metric_stat_s {
    Some(s) =>
      if s == "avg" || s == "max" || s == "p95" {
        s
      } else {
        raise @io.IoError::Invalid(
          "invalid metric-stat: " + s + " (avg|max|p95)",
        )
      }
    None => "avg"
  }
  // Window buffer cap: a large window on a high-traffic stream used to grow
  // the in-memory buffer without bound; the oldest records are dropped and
  // the count is reported in the summary.
  let buffer_max : Int32 = match buffer_max_s {
    Some(v) => {
      let n = @string.parse_int(v) catch {
        _ => raise @io.IoError::Invalid("invalid buffer-max: " + v)
      }
      if n < 1 {
        1
      } else {
        n
      }
    }
    None => 100000
  }
  let min_samples : Int32 = match min_samples_s {
    Some(v) =>
      @string.parse_int(v) catch {
        _ => raise @io.IoError::Invalid("invalid min-samples: " + v)
      }
    None => 1
  }
  if min_samples < 0 {
    raise @io.IoError::Invalid("min-samples must be >= 0")
  }
  let resolve_after : Int32 = match resolve_after_s {
    Some(v) =>
      @string.parse_int(v) catch {
        _ => raise @io.IoError::Invalid("invalid resolve-after: " + v)
      }
    None => 1
  }
  if resolve_after < 1 {
    raise @io.IoError::Invalid("resolve-after must be >= 1")
  }
  // Suppression window (5.4): until this epoch-ms, transitions are still
  // emitted for audit but no external channel is contacted (maintenance).
  let snooze_until : Int64 = match snooze_until_s {
    Some(v) =>
      @string.parse_int64(v) catch {
        _ => raise @io.IoError::Invalid("invalid snooze-until: " + v)
      }
    None => 0
  }
  // Re-alert period (5.4): while firing, re-send the alert every S seconds
  // so an ongoing outage stays visible — the transition dedup would
  // otherwise stay silent for hours. 0 disables (legacy behaviour).
  let realert_ms : Int64 = match realert_sec_s {
    Some(v) =>
      (@string.parse_int64(v) catch {
        _ => raise @io.IoError::Invalid("invalid re-alert-sec: " + v)
      }) *
      (1000 : Int64)
    None => 0
  }
  if realert_ms < 0 {
    raise @io.IoError::Invalid("re-alert-sec must be >= 0")
  }
  let win_ms = (@string.parse_int64(window_sec) catch {
      _ => raise @io.IoError::Invalid("invalid window-sec: " + window_sec)
    }) *
    (1000 : Int64)
  if win_ms <= 0 {
    raise @io.IoError::Invalid("window-sec must be positive")
  }
  let match_b : Bytes? = Some(@utf8.encode(match_text))
  let metric_b : Bytes? = match metric {
    Some(m) => Some(@utf8.encode(m))
    None => None
  }
  let metric_thr : Double? = match metric_threshold {
    Some(v) => {
      let w : Double = @string.parse_double(v) catch {
        _ => raise @io.IoError::Invalid("invalid metric-threshold: " + v)
      }
      if w < 0.0 {
        // A negative latency/error threshold is satisfied by every metric
        // value, so the watch fires on every evaluation — same alarm-storm
        // shape as threshold <= 0. 0 stays legal (floor-style indicators).
        raise @io.IoError::Invalid("metric-threshold must be >= 0: " + v)
      }
      Some(w)
    }
    None => None
  }
  // Notify-parameter hygiene runs HERE, before the eval loop: a newline in
  // the recipient or SMTP URL is a one-shot configuration error, and
  // notify_extra's own check lives inside the loop where its raise would be
  // swallowed by the per-notification failure counting on a long-running
  // watch (the process would keep looping instead of exiting).
  for (label, v) in [("email", email_to), ("smtp-url", smtp_url)] {
    match v {
      Some(t) =>
        if @core.bytes_contains(@utf8.encode(t), b"\n") ||
          @core.bytes_contains(@utf8.encode(t), b"\r") {
          raise @io.IoError::Invalid(
            label + " must not contain newlines (header injection)",
          )
        }
      None => ()
    }
  }
  match (metric_b, metric_thr) {
    (Some(_), None) =>
      raise @io.IoError::Invalid("--metric requires --metric-threshold")
    (None, Some(_)) =>
      raise @io.IoError::Invalid("--metric-threshold requires --metric")
    _ => ()
  }
  let min_rank : Int32? = match level_min {
    Some(l) => {
      let r = @core.level_rank(@utf8.encode(l))
      if r < 0 {
        raise @io.IoError::Invalid("invalid level: " + l)
      }
      Some(r)
    }
    None => None
  }
  let service_b : Bytes? = match service {
    Some(sv) => Some(@utf8.encode(sv))
    None => None
  }
  let every = match every_ms {
    Some(v) => {
      let w : Int32 = @string.parse_int(v) catch {
        _ => raise @io.IoError::Invalid("invalid every: " + v)
      }
      if w >= 1 {
        w
      } else {
        // sleep_ms(0) returns immediately: every=0 turns the 1s-idle eval
        // loop into a busy poll burning a full core on a quiet directory
        // (4.5 fourth round, same floor contract as MOONLOG_FOLLOW_INTERVAL).
        raise @io.IoError::Invalid("every must be >= 1ms: " + w.to_string())
      }
    }
    None => 1000
  }
  let metric_mode = metric_b is Some(_)
  let win_s = (win_ms / (1000 : Int64)).to_string()
  let mut from : UInt64 = (0 : UInt64)
  let mut buf : Array[@core.Record] = []
  let mut firing = false
  let mut escalated = false
  let mut fired_at : Int64 = 0
  let esc_ms = match escalate_sec {
    Some(sv) => {
      let esc : Int64 = @string.parse_int64(sv) catch {
        _ => raise @io.IoError::Invalid("invalid escalate-sec: " + sv)
      }
      if esc < 0 {
        // A negative escalate delay makes "elapsed >= esc_ms" never true,
        // silently disabling escalation — the same quiet-off shape the
        // other numeric guards refused (4.6/5.3 rounds). 0 also keeps
        // escalation disabled (the esc_ms > 0 gate below) — an explicit
        // "no escalation" setting, so only negatives fail.
        raise @io.IoError::Invalid(
          "escalate-sec must be >= 0: " + esc.to_string(),
        )
      }
      esc * (1000 : Int64)
    }
    None => 0
  }
  run_locked(dir, false, () => {
    let log = open_log(dir)
    // `--once` evaluates the data already present (from 0); the resident
    // watch starts from the current tail (performance).
    from = if once { (0 : UInt64) } else { log.next_offset() }
    close_log(log)
  })
  @backend_native.install_shutdown_handler()
  let mut evals : Int32 = 0
  let mut firings : Int32 = 0
  let mut resolutions : Int32 = 0
  let mut escalations : Int32 = 0
  let mut calm_rounds : Int32 = 0
  let mut notified : Int32 = 0
  let mut notify_failures : Int32 = 0
  let mut suppressed_events : Int32 = 0
  let mut buffer_dropped : Int32 = 0
  // Records stamped further than a minute into the future (a producer with a
  // broken clock) would never age out of the trailing window and would fire
  // on every evaluation — one bad timestamp turning into a permanent alarm.
  // They are dropped once and counted; a minute of skew stays within normal
  // clock tolerance.
  let mut future_dropped : Int32 = 0
  let mut realerts : Int32 = 0
  let mut last_realert : Int64 = 0
  // Delivery retry (5.4): a transition is emitted once, so a failed first
  // delivery would otherwise be lost for the whole episode. Due=0 means no
  // retry pending; at most 3 attempts, 5s apart, then the endpoint is given
  // up (bounded, so a dead webhook cannot become its own storm).
  let mut notify_retry_due : Int64 = 0
  let mut notify_retry_n : Int32 = 0
  let mut notify_retries : Int32 = 0
  let mut go = true
  while go && !@backend_native.shutdown_requested() {
    // Pull new records into the window buffer.
    let mut got_new = false
    run_locked(dir, false, () => {
      let log = open_log(dir)
      let next = log.next_offset()
      if next > from {
        got_new = true
        let recs = log.scan_range(from, next)
        for rec in recs {
          // RBAC scope (6.1 parity with scan/query): a scoped role must not
          // see other tenants' records even in a long-running watch.
          if scope_allows_key(scope, rec.key) {
            buf.push(rec)
          }
        }
        from = next
      }
      close_log(log)
    })
    // Slide the window: drop records older than the trailing bound and
    // records stamped far into the future (they would otherwise never leave
    // the window and would re-fire on every evaluation).
    let now = now_ms()
    let suppressed = snooze_until > now
    let keep_from = now - win_ms
    let future_limit = now + 60_000L
    let fresh : Array[@core.Record] = []
    for rec in buf {
      if rec.timestamp > future_limit {
        future_dropped = future_dropped + 1
      } else if rec.timestamp >= keep_from {
        fresh.push(rec)
      }
    }
    buf = fresh
    // Buffer cap: keep the newest records, count what was dropped so the
    // truncation is observable in the summary.
    let excess = buf.length() - buffer_max
    if excess > 0 {
      let kept : Array[@core.Record] = []
      let mut k = 0
      for rec in buf {
        if k >= excess {
          kept.push(rec)
        }
        k = k + 1
      }
      buf = kept
      buffer_dropped = buffer_dropped + excess
    }
    // Evaluate the predicate over the window.
    let mut count = 0
    let mut sum : Double = 0.0
    let mut samples = 0
    let mut mx : Double? = None
    let vals : Array[Double] = []
    for rec in buf {
      let mut pass = true
      let needs_fields = match service_b {
        Some(_) => true
        None =>
          match min_rank {
            Some(_) => true
            None =>
              match metric_b {
                Some(_) => true
                None => false
              }
          }
      }
      let mut fields : Array[(Bytes, Bytes)] = []
      let mut sf_service : Bytes? = None
      let mut sf_level : Bytes? = None
      if needs_fields {
        // 5.3: live field filters/metrics read JSON values too (2.1
        // flattening), not just `k=v` pairs.
        fields = ctx_value_fields(rec.value)
        let sf = @core.schema_from_fields(fields, (0 : Int64))
        sf_service = sf.service
        sf_level = sf.level
      }
      match service_b {
        Some(sb) => {
          let mut sm = ctx_bytes_eq_ci(rec.key, sb)
          if !sm {
            sm = match sf_service {
              Some(sv) => ctx_bytes_eq_ci(sv, sb)
              None => false
            }
          }
          if !sm {
            pass = false
          }
        }
        None => ()
      }
      if pass {
        match min_rank {
          Some(r) => {
            let lr = match sf_level {
              Some(l) => @core.level_rank(follow_lower_ascii(l))
              None => -1
            }
            // Range filter requires a known level (same as query).
            if lr < 0 || lr < r {
              pass = false
            }
          }
          None => ()
        }
      }
      if pass {
        match match_b {
          Some(nb) =>
            if !match_needle(rec.key, nb, true) &&
              !match_needle(rec.value, nb, true) {
              pass = false
            }
          None => ()
        }
      }
      if pass {
        count = count + 1
        match metric_b {
          Some(mf) =>
            for pair in fields {
              if ctx_name_eq(pair.0, mf) || ctx_name_tail_eq(pair.0, mf) {
                let d_opt = parse_duration_ms(@utf8.decode_lossy(pair.1))
                match d_opt {
                  Some(d) => {
                    sum = sum + d
                    match mx {
                      Some(v) => if d > v { mx = Some(d) }
                      None => mx = Some(d)
                    }
                    if metric_stat == "p95" {
                      vals.push(d)
                    }
                    samples = samples + 1
                    // One sample per record: a JSON value carrying both
                    // `latency` and `error.latency` (OTel exception shape)
                    // used to contribute the same request twice, doubling
                    // the sample count and letting the nested outlier drag
                    // p95/max into a false alert. Name the nested field
                    // explicitly (`--metric error.latency`) to monitor it.
                    break
                  }
                  None => ()
                }
              }
            }
          None => ()
        }
      }
    }
    // Violation check: count mode or metric mode. The metric statistic is
    // avg (legacy default) or max/p95 — avg smooths latency spikes away, so
    // the same window can hide a breach that max/p95 expose.
    let metric_thr_v : Double = match metric_thr {
      Some(v) => v
      None => 0.0
    }
    let metric_value : Double = if metric_b is Some(_) {
      if metric_stat == "avg" {
        if samples > 0 {
          sum / samples.to_double()
        } else {
          0.0
        }
      } else if metric_stat == "max" {
        match mx {
          Some(v) => v
          None => 0.0
        }
      } else if vals.length() == 0 {
        0.0
      } else {
        vals.sort()
        pct_of(vals, 0.95)
      }
    } else {
      0.0
    }
    let violated : Bool = match metric_b {
      Some(_) =>
        samples > 0 && samples >= min_samples && metric_value > metric_thr_v
      None => count > threshold_n
    }
    evals = evals + 1
    let cur_value : String = if metric_b is Some(_) {
      metric_value.to_string()
    } else {
      count.to_string()
    }
    let kind_str = if metric_mode { "metric" } else { "threshold" }
    let thr_str = match metric_thr {
      Some(v) => v.to_string()
      None => threshold_n.to_string()
    }
    let sup_json = if suppressed { ",\"suppressed\":true" } else { "" }
    // firing/resolved state machine — one notification per transition.
    // `--resolve-after N` requires N consecutive calm evaluations before
    // RESOLVED, so a flapping window cannot produce an alert storm.
    if violated {
      calm_rounds = 0
      if !firing {
        firing = true
        firings = firings + 1
        fired_at = now
        last_realert = now
        let event = "{\"kind\":\"" +
          kind_str +
          "\",\"rule\":\"" +
          json_escape_str(match_text) +
          "\",\"state\":\"firing\",\"value\":" +
          cur_value +
          ",\"threshold\":" +
          thr_str +
          ",\"window_sec\":" +
          win_s +
          ",\"stat\":\"" +
          metric_stat +
          "\",\"ts\":" +
          now.to_string() +
          sup_json +
          "}"
        if json {
          println(event)
        } else if metric_mode {
          println(
            "ALERT firing " +
            metric_stat +
            "(" +
            bytes_to_string(
              match metric_b {
                Some(m) => m
                None => b""
              },
            ) +
            ")=" +
            cur_value +
            " over window " +
            win_s +
            "s",
          )
        } else {
          println(
            "ALERT firing count=" + cur_value + " over window " + win_s + "s",
          )
        }
        let summary = "ALERT firing " +
          kind_str +
          " value=" +
          cur_value +
          " over window " +
          win_s +
          "s"
        if suppressed {
          suppressed_events = suppressed_events + 1
          if !json {
            println("  (notification suppressed)")
          }
        } else {
          notified = notified + 1
          let fails = notify_extra(
              summary, dingtalk, wecom, email_to, smtp_url, notify_dry, json,
            ) +
            dispatch_notification(event, notify_file, webhook, notify_dry, json)
          if fails > 0 {
            notify_failures = notify_failures + fails
            notify_retry_due = now + 5_000L
            notify_retry_n = 0
            if !json {
              println(
                "warning: " +
                fails.to_string() +
                " notification channel(s) failed",
              )
            }
          } else {
            notify_retry_due = 0
            notify_retry_n = 0
          }
        }
        @backend_native.flush_stdout()
      }
    } else if firing {
      calm_rounds = calm_rounds + 1
      if calm_rounds >= resolve_after {
        firing = false
        resolutions = resolutions + 1
        calm_rounds = 0
        notify_retry_due = 0
        notify_retry_n = 0
        let event = "{\"kind\":\"" +
          kind_str +
          "\",\"rule\":\"" +
          json_escape_str(match_text) +
          "\",\"state\":\"resolved\",\"value\":" +
          cur_value +
          ",\"threshold\":" +
          thr_str +
          ",\"window_sec\":" +
          win_s +
          ",\"stat\":\"" +
          metric_stat +
          "\",\"ts\":" +
          now.to_string() +
          sup_json +
          "}"
        if json {
          println(event)
        } else {
          println("RESOLVED value=" + cur_value)
        }
        let summary = "RESOLVED " +
          kind_str +
          " value=" +
          cur_value +
          " (window " +
          win_s +
          "s)"
        if suppressed {
          suppressed_events = suppressed_events + 1
          if !json {
            println("  (notification suppressed)")
          }
        } else {
          notified = notified + 1
          let fails = notify_extra(
              summary, dingtalk, wecom, email_to, smtp_url, notify_dry, json,
            ) +
            dispatch_notification(event, notify_file, webhook, notify_dry, json)
          if fails > 0 {
            notify_failures = notify_failures + fails
            if !json {
              println(
                "warning: " +
                fails.to_string() +
                " notification channel(s) failed",
              )
            }
          }
        }
        @backend_native.flush_stdout()
      }
    }
    // Bounded delivery retry (5.4): see the state variables above.
    if violated &&
      firing &&
      notify_retry_due > 0 &&
      !suppressed &&
      now >= notify_retry_due &&
      notify_retry_n < 3 {
      notify_retry_n = notify_retry_n + 1
      notify_retries = notify_retries + 1
      let event = "{\"kind\":\"" +
        kind_str +
        "\",\"rule\":\"" +
        json_escape_str(match_text) +
        "\",\"state\":\"firing\",\"retry\":true,\"value\":" +
        cur_value +
        ",\"threshold\":" +
        thr_str +
        ",\"window_sec\":" +
        win_s +
        ",\"stat\":\"" +
        metric_stat +
        "\",\"ts\":" +
        now.to_string() +
        sup_json +
        "}"
      let summary = "ALERT retry firing " +
        kind_str +
        " value=" +
        cur_value +
        " over window " +
        win_s +
        "s"
      if json {
        println(event)
      } else {
        println(summary)
      }
      let fails = notify_extra(
          summary, dingtalk, wecom, email_to, smtp_url, notify_dry, json,
        ) +
        dispatch_notification(event, notify_file, webhook, notify_dry, json)
      if fails > 0 {
        notify_failures = notify_failures + fails
        notify_retry_due = if notify_retry_n >= 3 {
          (0 : Int64)
        } else {
          now + 5_000L
        }
        if !json {
          println(
            "warning: " +
            fails.to_string() +
            " notification channel(s) failed (retry " +
            notify_retry_n.to_string() +
            "/3)",
          )
        }
      } else {
        notify_retry_due = 0
        notify_retry_n = 0
      }
      @backend_native.flush_stdout()
    }
    // Re-alert (5.4): while still firing, re-send the alert every
    // --re-alert-sec so an ongoing outage stays visible — the transition
    // dedup alone would go silent after the first ALERT. Bounded by the
    // period (no storm) and suppressed by --snooze-until like any delivery.
    if violated &&
      firing &&
      realert_ms > 0 &&
      notify_retry_due == 0 &&
      now - last_realert >= realert_ms {
      realerts = realerts + 1
      last_realert = now
      let event = "{\"kind\":\"" +
        kind_str +
        "\",\"rule\":\"" +
        json_escape_str(match_text) +
        "\",\"state\":\"firing\",\"realert\":true,\"value\":" +
        cur_value +
        ",\"threshold\":" +
        thr_str +
        ",\"window_sec\":" +
        win_s +
        ",\"stat\":\"" +
        metric_stat +
        "\",\"ts\":" +
        now.to_string() +
        sup_json +
        "}"
      if json {
        println(event)
      } else {
        println(
          "ALERT re-firing " +
          kind_str +
          " value=" +
          cur_value +
          " over window " +
          win_s +
          "s",
        )
      }
      let summary = "ALERT still firing " +
        kind_str +
        " value=" +
        cur_value +
        " over window " +
        win_s +
        "s"
      if suppressed {
        suppressed_events = suppressed_events + 1
        if !json {
          println("  (notification suppressed)")
        }
      } else {
        notified = notified + 1
        let fails = notify_extra(
            summary, dingtalk, wecom, email_to, smtp_url, notify_dry, json,
          ) +
          dispatch_notification(event, notify_file, webhook, notify_dry, json)
        if fails > 0 {
          notify_failures = notify_failures + fails
          if !json {
            println(
              "warning: " +
              fails.to_string() +
              " notification channel(s) failed",
            )
          }
        }
      }
      @backend_native.flush_stdout()
    }
    // Escalation (5.4): still firing after --escalate-sec -> one ESCALATED
    // notification per episode (bounded, no storm).
    if esc_ms > 0 && firing && !escalated && now - fired_at >= esc_ms {
      escalated = true
      escalations = escalations + 1
      let event = "{\"kind\":\"escalation\",\"rule\":\"" +
        json_escape_str(match_text) +
        "\",\"state\":\"escalated\",\"value\":" +
        cur_value +
        ",\"elapsed_ms\":" +
        (now - fired_at).to_string() +
        ",\"ts\":" +
        now.to_string() +
        sup_json +
        "}"
      let summary = "ESCALATED " +
        kind_str +
        " value=" +
        cur_value +
        " still firing after " +
        (now - fired_at).to_string() +
        "ms"
      if json {
        println(event)
      } else {
        println(summary)
      }
      if suppressed {
        suppressed_events = suppressed_events + 1
        if !json {
          println("  (notification suppressed)")
        }
      } else {
        notified = notified + 1
        let fails = dispatch_notification(
            event, notify_file, webhook, notify_dry, json,
          ) +
          notify_extra(
            summary, dingtalk, wecom, email_to, smtp_url, notify_dry, json,
          )
        if fails > 0 {
          notify_failures = notify_failures + fails
          if !json {
            println(
              "warning: " +
              fails.to_string() +
              " notification channel(s) failed",
            )
          }
        }
      }
      @backend_native.flush_stdout()
    }
    if once {
      go = false
    } else if got_new {
      // Fresh records are present: re-pull/re-evaluate immediately so the
      // alert fires within a processing round instead of waiting out --every.
      @backend_native.sleep_ms(1)
    } else {
      @backend_native.sleep_ms(every)
    }
  }
  if json {
    println(
      "{\"kind\":\"summary\",\"evals\":" +
      evals.to_string() +
      ",\"firings\":" +
      firings.to_string() +
      ",\"resolved\":" +
      resolutions.to_string() +
      ",\"escalated\":" +
      escalations.to_string() +
      ",\"notified\":" +
      notified.to_string() +
      ",\"notify_failures\":" +
      notify_failures.to_string() +
      ",\"suppressed\":" +
      suppressed_events.to_string() +
      ",\"buffered\":" +
      buf.length().to_string() +
      ",\"buffer_dropped\":" +
      buffer_dropped.to_string() +
      ",\"future_dropped\":" +
      future_dropped.to_string() +
      ",\"realerts\":" +
      realerts.to_string() +
      ",\"retries\":" +
      notify_retries.to_string() +
      ",\"stat\":\"" +
      metric_stat +
      "\",\"window_sec\":" +
      win_s +
      "}",
    )
  } else {
    println(
      "(watch ended, window " +
      win_s +
      "s, buffered " +
      buf.length().to_string() +
      " records, evals " +
      evals.to_string() +
      ", firings " +
      firings.to_string() +
      ", resolved " +
      resolutions.to_string() +
      ", notified " +
      notified.to_string() +
      ", notify_failures " +
      notify_failures.to_string() +
      ", suppressed " +
      suppressed_events.to_string() +
      ", re-alerts " +
      realerts.to_string() +
      ", retries " +
      notify_retries.to_string() +
      ", stat " +
      metric_stat +
      ", buffer_dropped " +
      buffer_dropped.to_string() +
      ", future_dropped " +
      future_dropped.to_string() +
      ")",
    )
  }
  @backend_native.flush_stdout()
}

///   watch <dir> <match-text> --threshold N [--window-sec S] [--every ms]
///            [--metric <field> --metric-threshold <v>] [--metric-stat <s>]
///            [--buffer-max N] [--level-min <lv>]
///            [--service <svc>] [--min-samples N] [--resolve-after N]
///            [--snooze-until <ms>] [--escalate-sec S] [--re-alert-sec S]
///            [--notify-file <f>] [--webhook <url>]
///            [--dingtalk <url>] [--wecom <url>]
///            [--email <to> --smtp-url <url>] [--notify-dry-run]
///            [--json] [--once]
///                                    sliding-window threshold watch (5.3):
///                                    re-evaluates the trailing window every
///                                    cycle; count or metric modes (JSON and
///                                    KV values both parsed) — the metric
///                                    statistic is `--metric-stat avg|max|p95`
///                                    (avg default, legacy; max/p95 surface
///                                    latency spikes that avg smooths away);
///                                    records outside the RBAC data scope are
///                                    never buffered; the buffer is capped at
///                                    `--buffer-max` records (oldest dropped,
///                                    count in the summary); firing/resolved
///                                    state machine emits one notification per
///                                    transition, with --min-samples/
///                                    --resolve-after guarding spikes and
///                                    flapping (no alert storms);
///                                    --re-alert-sec re-sends the alert every
///                                    S seconds while still firing (0=off) so
///                                    an ongoing outage stays visible;
///                                    --snooze-until suppresses delivery
///                                    during maintenance (events still marked
///                                    suppressed=true); the summary reports
///                                    notified/notify_failures/suppressed/
///                                    buffer_dropped/future_dropped so
///                                    reachability and truncation are
///                                    observable (records stamped more than
///                                    a minute in the future are dropped, so a
///                                    broken producer clock cannot re-fire
///                                    forever); empty windows yield p95=0
///                                    instead of aborting; failed deliveries
///                                    retry up to 3 times, 5s apart (retries
///                                    in the summary), and robot errcode != 0
///                                    counts as a delivery failure, so a
///                                    transient webhook outage does not lose
///                                    the alert; fresh
///                                    records re-evaluate immediately; events
///                                    are flushed for real-time pipes;
///                                    SIGTERM/SIGINT exits with a summary

///|
/// Baseline anomaly detection: count records matching `--match` per UTC
/// window, compute the mean and standard deviation of the window counts, and
/// flag windows whose z-score exceeds `--sigma` (default 3) — provided at
/// least `--min-windows` (default 3) windows exist. Flagged windows print to
/// stdout and may be delivered to `--notify-file` (JSON lines).
fn cmd_baseline(
  dir : String,
  match_text : String?,
  window : String,
  sigma : String?,
  min_windows : String?,
  notify_file : String?,
  webhook : String?,
) -> Unit raise @io.IoError {
  if window != "minute" && window != "hour" && window != "day" {
    raise @io.IoError::Invalid(
      "invalid window: " + window + " (minute|hour|day)",
    )
  }
  let sigma_i = match sigma {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid sigma: " + s)
      }
    None => 3
  }
  let sigma_v = sigma_i.to_double()
  let min_n = match min_windows {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid min-windows: " + s)
      }
    None => 3
  }
  let needle : Bytes? = match match_text {
    Some(s) => Some(@utf8.encode(s))
    None => None
  }
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let counts : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      let pass = match needle {
        Some(n) =>
          match_needle(rec.key, n, true) || match_needle(rec.value, n, true)
        None => true
      }
      if pass {
        bump_string(counts, @core.format_utc(rec.timestamp, window))
      }
      true
    })
    let labels : Array[String] = []
    for k in counts.keys() {
      labels.push(k)
    }
    labels.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    if labels.length() < min_n {
      println(
        "(insufficient windows: " +
        labels.length().to_string() +
        " < " +
        min_n.to_string() +
        ")",
      )
    } else {
      let n = labels.length()
      let mut sum = 0.0
      for label in labels {
        match counts.get(label) {
          Some(c) => sum = sum + c.to_double()
          None => ()
        }
      }
      let mean = sum / n.to_double()
      let mut var_sum = 0.0
      for label in labels {
        match counts.get(label) {
          Some(c) => {
            let d = c.to_double() - mean
            var_sum = var_sum + d * d
          }
          None => ()
        }
      }
      let stddev = sqrt_double(var_sum / n.to_double())
      let mut anomalies = 0
      for label in labels {
        let c = match counts.get(label) {
          Some(c) => c
          None => 0
        }
        let z = if stddev > 0.0 { (c.to_double() - mean) / stddev } else { 0.0 }
        let abnormal = abs_double(z) > sigma_v
        if abnormal {
          anomalies = anomalies + 1
          let event = "{\"kind\":\"baseline\",\"window\":\"" +
            label +
            "\",\"count\":" +
            c.to_string() +
            ",\"z\":" +
            z.to_string() +
            "}"
          ignore(
            dispatch_notification(event, notify_file, webhook, false, false),
          )
        }
        println(
          label +
          "  count=" +
          c.to_string() +
          "  mean=" +
          mean.to_string() +
          "  sd=" +
          stddev.to_string() +
          "  z=" +
          z.to_string() +
          (if abnormal { "  ANOMALY" } else { "" }),
        )
      }
      println(
        "(windows " +
        n.to_string() +
        ", anomalies " +
        anomalies.to_string() +
        ")",
      )
    }
    close_log(log)
  })
}

///|
/// Load the RBAC rules from `<dir>/RBAC` (empty when the file is missing or
/// unreadable).

///|
/// The data scope of the current RBAC role (6.1): None when the directory is
/// in open local mode, the role is unscoped, or the role cannot be resolved.
/// Dispatch has already rejected unmatched tokens, so a non-empty prefix here
/// is authoritative.
fn active_scope(dir : String) -> Bytes? {
  if !@backend_native.file_exists(dir + "/RBAC") {
    return None
  }
  let rules = load_rbac_rules(dir)
  let token = match @env.get_env_var("MOONLOG_TOKEN") {
    Some(t) => @utf8.encode(t)
    None => b""
  }
  match @core.rbac_find(rules, token) {
    Some(role) => role.scope
    None => None
  }
}

///|
/// Whether `key` falls inside the data scope (None = whole index). Prefixes
/// need a boundary (6.1): a bare `proj-a` must not match `proj-ab/secret` or
/// `proj-a-public`. A prefix ending in `/`, `:`, `-`, `_` or `.` is an
/// explicit separator, so plain startswith applies; otherwise the next key
/// byte must be `/` or `:`. Mirrors `rbac_scope_allows` in core.
fn scope_allows_key(scope : Bytes?, key : Bytes) -> Bool {
  match scope {
    None => true
    Some(prefix) => {
      if prefix.length() == 0 || key.length() < prefix.length() {
        return false
      }
      let mut i = 0
      while i < prefix.length() {
        if key.at(i) != prefix.at(i) {
          return false
        }
        i = i + 1
      }
      if key.length() == prefix.length() {
        return true
      }
      let last = prefix.at(prefix.length() - 1).to_int()
      if last == 47 || last == 58 || last == 45 || last == 95 || last == 46 {
        return true
      }
      let next = key.at(prefix.length()).to_int()
      next == 47 || next == 58
    }
  }
}

///|
/// Audit a data-scope violation as a deny (6.1), so cross-project attempts are
/// attributable like command-level denials.
fn record_scope_denied(dir : String, cmd : String, key : Bytes) -> Unit {
  audit_log(dir, audit_actor(dir), cmd, "deny", "scope:" + bytes_to_string(key))
}

///|
/// Reject a key outside the current role's data scope with an explicit error
/// (6.1); the denial is audited. Used by write and single-key read paths.
fn require_scope(
  dir : String,
  cmd : String,
  key : Bytes,
) -> Unit raise @io.IoError {
  if !scope_allows_key(active_scope(dir), key) {
    record_scope_denied(dir, cmd, key)
    raise @io.IoError::Invalid(
      "permission denied: key '" +
      bytes_to_string(key) +
      "' is outside the role's data scope",
    )
  }
}

///|
/// Whole-index operations that a scoped role must not run even with `allow=*`
/// (6.1 index isolation): they copy, delete, renumber or reconfigure the whole
/// directory and would bypass the key-prefix scope.
fn global_only_cmd(cmd : String) -> Bool {
  let list : Array[String] = [
    "backup", "restore", "archive", "export", "replicate", "ha-failover", "ha-rebalance",
    "ha-watch", "drill", "recover", "compact", "compact-expired", "merge", "prune",
    "prune-bytes", "prune-before", "prune-expired", "prune-superseded", "compress",
    "tier", "import", "maintain", "ttl-expire", "fsck", "selfmon", "serve", "rbac",
    "quota",
    // Store-wide aggregate reads (6.1 fourth pass): `stats` and `partitions`
    // report record/byte totals and per-segment time spans for the WHOLE
    // directory — the exact tenant-scale leakage that a scoped role must not
    // see (team-a on a mixed proj-a/proj-b store read records=12 bytes=840
    // including the other tenant's 7 records, while `scan` on the same
    // directory correctly showed only its own 5). The HTTP /stats endpoint
    // has been unscoped-only since 6.2 (M171); the CLI now matches that
    // contract instead of diverging from it.
     "stats", "partitions",
    // Directory-level configuration commands (6.1 third pass): they rewrite
    // PARTITION/SCHEMA/TIER/MASK/META, which governs every tenant's write
    // path — a scoped role must not reconfigure the whole directory.
     "partition-policy", "schema-policy", "tier-policy", "mask-policy", "meta-policy",
    // Whole-store audit trail queries: the JSONL files mix every role's
    // events, so a scoped role would read cross-tenant operation history.
     "audit", "ttl-audit",
    // Bulk benchmark writes land under the bench: prefix, outside any role
    // scope, and its verify expects exactly `count` records in the directory.
     "bench-write",
  ]
  for c in list {
    if c == cmd {
      return true
    }
  }
  false
}

///|
fn load_rbac_rules(dir : String) -> Array[@core.RbacRole] {
  let data = @backend_native.read_file(dir + "/RBAC")
  let rules : Array[@core.RbacRole] = []
  let mut start = 0
  let mut i = 0
  while i <= data.length() {
    if i == data.length() || data.at(i).to_int() == 10 {
      let line = @core.slice(data, start, i)
      if line.length() > 0 {
        match @core.parse_rbac_line(line) {
          Some(r) => rules.push(r)
          None => ()
        }
      }
      start = i + 1
    }
    i = i + 1
  }
  rules
}

///|
/// Whether `cmd` may run against `dir`: unrestricted when no RBAC file exists
/// (the local CLI default), otherwise MOONLOG_TOKEN must match a role whose
/// allow list contains the command (or `*`).
fn rbac_check(dir : String, cmd : String) -> Bool {
  if !@backend_native.file_exists(dir + "/RBAC") {
    return true
  }
  let rules = load_rbac_rules(dir)
  let token = match @env.get_env_var("MOONLOG_TOKEN") {
    Some(t) => @utf8.encode(t)
    None => b""
  }
  match @core.rbac_find(rules, token) {
    Some(role) => @core.rbac_allows(role, @utf8.encode(cmd))
    None => false
  }
}

///|
/// Commands that leave an operation-audit trail (6.3): queries, exports,
/// destructive maintenance/deletes and configuration changes. Writes and
/// ingest are not audited — the log itself is the record — and consumer
/// cursor management is not a key operation.
let audit_cmds : Array[String] = [
  "get", "getkey", "get-many", "getkey-live", "has-key", "scan", "scan-prefix", "scan-range",
  "scan-time", "tail", "follow", "search", "query", "context", "aggregate", "cluster",
  "trend", "alert", "baseline", "dashboard", "anomalies", "watch", "cursor", "cursor-lag",
  "cursor-list", "stats", "partitions", "export", "export-jsonl", "archive", "backup",
  "drill", "purge", "delete", "prune", "prune-bytes", "prune-before", "prune-expired",
  "prune-superseded", "merge", "compact", "compact-expired", "compress", "tier",
  "ttl-expire", "restore", "recover", "maintain", "rbac", "partition-policy", "schema-policy",
  "tier-policy", "mask-policy", "meta-policy", "ha-failover", "ha-rebalance", "ha-status",
  "quota", "audit",
  // 6.1/6.3 third pass: configuration commands and HA state changes added
  // after M172 were leaving no trail.
   "tier-policy", "ttl-audit", "ha-watch",
  // 6.3 third pass: destructive repair, data replication and bulk restore
  // are key operations — they move, isolate or re-append whole segments.
   "fsck", "replicate", "import",
  // 6.3 fourth pass: bench-write is a write operation (bench: prefix) that
  // M209 wired into quotas and M208 into whole-index RBAC, but it never
  // made this list — bulk benchmark writes left no trail at all. A benchmark
  // that can shift tenant quotas and record counts is a key operation.
   "bench-write",
  // 6.3 fifth pass: exposing the HTTP push endpoint or starting the resident
  // server is an operations/configuration change; without this entry the
  // trail had no record of who opened the endpoint and when.
   "http", "serve",
]

///|
/// Whether `cmd` belongs to the audited set (6.3).
fn audit_cmd_listed(cmd : String) -> Bool {
  for c in audit_cmds {
    if c == cmd {
      return true
    }
  }
  false
}

///|
/// Whether operation auditing (6.3) is in force for `dir`: explicitly opted
/// in by the presence of `AUDIT.log` (e.g. `touch AUDIT.log`), or implicit
/// because RBAC is in force (denials were always recorded there).
fn audit_enabled(dir : String) -> Bool {
  @backend_native.file_exists(dir + "/AUDIT") ||
  @backend_native.file_exists(dir + "/AUDIT.log") ||
  @backend_native.file_exists(dir + "/RBAC")
}

///|
/// Who is behind this invocation for audit purposes: the MOONLOG_TOKEN's
/// RBAC role when RBAC is in force (tokens themselves never land in the
/// log), `unknown` for an unmatched token, `local` in open local mode.
fn audit_actor(dir : String) -> String {
  if !@backend_native.file_exists(dir + "/RBAC") {
    return "local"
  }
  let rules = load_rbac_rules(dir)
  let token = match @env.get_env_var("MOONLOG_TOKEN") {
    Some(t) => @utf8.encode(t)
    None => b""
  }
  match @core.rbac_find(rules, token) {
    Some(r) => bytes_to_string(r.name)
    None => "unknown"
  }
}

///|
/// Compact summary of a command's arguments for the audit trail: the
/// space-joined arguments after `<dir>` (start=3), truncated to 200
/// characters. RBAC credentials never land in the log — the token of
/// `add`/`init` is masked.
fn audit_target(cmd : String, args : Array[String], start : Int32) -> String {
  let sb = StringBuilder()
  let mut i = start
  let mut first = true
  while i < args.length() {
    let masked = cmd == "rbac" &&
      args.length() > 3 &&
      ((args[3] == "add" && i == 5) || (args[3] == "init" && i == 4))
    if !first {
      sb.write_string(" ")
    }
    sb.write_string(if masked { mask_token(args[i]) } else { args[i] })
    first = false
    i = i + 1
  }
  let s = sb.to_string()
  if s.length() > 200 {
    s[0:200].to_owned() + "..."
  } else {
    s
  }
}

///|
/// The audit trail path (6.3): `<dir>/AUDIT` — deliberately without a
/// `.log` suffix, which the recovery pass would treat as a segment file and
/// truncate to zero (the 6.3 smoke caught exactly that). A legacy
/// `AUDIT.log` (M109-era denial trail) is renamed forward on first use so
/// history survives.
fn audit_path(dir : String) -> String {
  let legacy = dir + "/AUDIT.log"
  if @backend_native.file_exists(legacy) {
    ignore(@backend_native.rename_file(legacy, dir + "/AUDIT"))
  }
  dir + "/AUDIT"
}

///|
/// Render a CRC32 as 8 lowercase hex characters (6.3 chain integrity).
fn crc32_hex(v0 : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  let arr : Array[Int32] = []
  let mut v = v0
  let mut i = 0
  while i < 8 {
    arr.push((v % 16).to_int())
    v = v / 16
    i = i + 1
  }
  let sb = StringBuilder()
  let mut j = 7
  while j >= 0 {
    sb.write_char(digits[arr[j]])
    j = j - 1
  }
  sb.to_string()
}

///|
/// In-process chain tail cache: (audit path, file size at cache time, CRC32
/// hex of its last complete line). Refreshed by every append in this
/// process; rotation resets the entry so the fresh trail starts a new chain.
/// The size is the freshness probe: another long-lived process (the HTTP
/// gateway records denials while operator CLI commands append to the same
/// AUDIT) may have grown the file since our last append — trusting the cached
/// hex then would link a new event to a tail that is no longer the last row,
/// and the next `audit --verify` would report a broken chain that nobody
/// broke. Cross-process appends are handled by re-reading the tail on a
/// size mismatch or a cache miss.
let audit_chain_cache : Array[(String, Int64, String)] = []

///|
fn set_audit_chain_tail(path : String, size : Int64, crc : UInt32) -> Unit {
  let hex = crc32_hex(crc)
  let mut i = 0
  while i < audit_chain_cache.length() {
    if audit_chain_cache[i].0 == path {
      audit_chain_cache[i] = (path, size, hex)
      return
    }
    i = i + 1
  }
  audit_chain_cache.push((path, size, hex))
}

///|
/// CRC32-hex of the audit file's last complete line — the `prev` the next
/// event links to (`00000000` when the file is empty). The in-process cache
/// keeps consecutive appends O(1) as long as the file has not grown under
/// us; a miss (or a size mismatch — the file was appended by another
/// process) re-reads the file, whose size is bounded by the auto-rotate cap.
fn audit_prev_hash(path : String) -> String {
  let sz = @backend_native.file_size(path)
  for entry in audit_chain_cache {
    if entry.0 == path && entry.1 == sz {
      return entry.2
    }
  }
  let data = @backend_native.read_file(path)
  let n = data.length()
  let mut end = n
  while end > 0 && data.at(end - 1).to_int() == 10 {
    end = end - 1
  }
  if end == 0 {
    set_audit_chain_tail(path, n.to_int64(), (0 : UInt32))
    return "00000000"
  }
  let mut start = end
  while start > 0 && data.at(start - 1).to_int() != 10 {
    start = start - 1
  }
  let hex = crc32_hex(@core.crc32(@core.slice(data, start, end)))
  set_audit_chain_tail(
    path,
    n.to_int64(),
    @core.crc32(@core.slice(data, start, end)),
  )
  hex
}

///|
/// Auto-rotate threshold in bytes for the live audit trail (6.3 third
/// pass): `MOONLOG_AUDIT_ROTATE_BYTES` overrides the 64 MiB default; 0
/// disables auto-rotation (manual `audit --rotate` still works). Without a
/// cap a long-lived directory grows AUDIT until the disk fills, and an
/// audit trail the store can no longer afford to write is no trail.
fn audit_auto_rotate_bytes() -> Int64 {
  match @env.get_env_var("MOONLOG_AUDIT_ROTATE_BYTES") {
    Some(s) => @string.parse_int64(s) catch { _ => 67108864L }
    None => 67108864L
  }
}

///|
/// Rotate the live audit trail into `AUDIT.N` (6.3): shift existing
/// rotations up, drop rotations beyond `keep`, move `AUDIT` to `AUDIT.1`,
/// and start a fresh trail whose first event is rotate-complete. The caller
/// holds the directory exclusive lock (manual `audit --rotate`) or acquired
/// it non-blockingly (auto-rotation). Silent — callers print their own note.
fn audit_rotate_locked(dir : String, keep_n : Int32) -> Unit {
  let base = audit_path(dir)
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  for n in names {
    if n.has_prefix("AUDIT.") && !n.has_suffix(".head") {
      let s = @string.parse_int(n[6:n.length()].to_owned()) catch { _ => -1 }
      if s >= keep_n {
        ignore(@backend_native.remove_file(dir + "/" + n))
        // The pin log follows its trail; pruning a rotation prunes its pins.
        if @backend_native.file_exists(dir + "/" + n + ".head") {
          ignore(@backend_native.remove_file(dir + "/" + n + ".head"))
        }
      }
    }
  }
  let mut i = keep_n - 1
  while i >= 1 {
    let from = base + "." + i.to_string()
    let to = base + "." + (i + 1).to_string()
    if @backend_native.file_exists(from) {
      ignore(@backend_native.rename_file(from, to))
    }
    i = i - 1
  }
  if @backend_native.file_exists(base) {
    ignore(@backend_native.rename_file(base, base + ".1"))
  }
  // The pin log follows its trail: AUDIT.head -> AUDIT.1.head, so the
  // archived trail keeps its pins and verify --all can still check them.
  if @backend_native.file_exists(audit_anchor_path(base)) {
    ignore(
      @backend_native.rename_file(
        audit_anchor_path(base),
        audit_anchor_path(base + ".1"),
      ),
    )
  }
  ignore(@backend_native.write_file(base, b"") catch { _ => () })
  set_audit_chain_tail(base, (0 : Int64), (0 : UInt32))
  audit_log(
    dir,
    audit_actor(dir),
    "audit",
    "allow",
    "rotate-complete keep=" + keep_n.to_string(),
  )
}

///|
/// Append one operation-audit event to `<dir>/AUDIT` (6.3): JSONL with
/// ts/actor/action/decision/target/prev, atomically appended (O_APPEND) so
/// concurrent CLI processes never lose events. `prev` carries the CRC32 hex
/// of the previous line (`00000000` at a chain head), giving `audit
/// --verify` a tamper-evidence chain: removing, inserting or rewriting a
/// middle row breaks the link even though every row stays individually
/// valid JSON. Failures are swallowed — auditing must not break the
/// operation it observes. When the live trail reaches the auto-rotate
/// threshold it rotates first, best effort: only when the exclusive lock is
/// immediately free (call sites already inside the lock, or losing a race,
/// skip and retry on the next event).
fn audit_log(
  dir : String,
  actor : String,
  action : String,
  decision : String,
  target : String,
) -> Unit {
  // `rbac init` audits before cmd_rbac creates the directory; ensure_dir is
  // idempotent, so every audit path survives a not-yet-created store dir.
  ignore(@backend_native.ensure_dir(dir))
  let cap = audit_auto_rotate_bytes()
  if cap > (0 : Int64) {
    let path = audit_path(dir)
    if @backend_native.file_size(path) >= cap {
      // timeout 0 = try-lock; a busy lock raises Syscall, which means "skip
      // the rotation for this event" (the next event retries).
      let lock = Some(@backend_native.DirLock::acquire_timeout(dir, true, 0)) catch {
        _ => None
      }
      match lock {
        Some(l) => {
          audit_rotate_locked(dir, 5)
          l.release()
        }
        None => ()
      }
    }
  }
  let path = audit_path(dir)
  let prev = audit_prev_hash(path)
  let line = "{\"ts\":" +
    now_ms().to_string() +
    ",\"actor\":\"" +
    json_escape_str(actor) +
    "\",\"action\":\"" +
    json_escape_str(action) +
    "\",\"decision\":\"" +
    decision +
    "\",\"target\":\"" +
    json_escape_str(target) +
    "\",\"prev\":\"" +
    prev +
    "\"}\n"
  let body = @utf8.encode(line)
  let ok : Bool = match
    (Some(@backend_native.append_file(path, body)) catch { _ => None }) {
    Some(_) => true
    None => false
  }
  // Roll the in-process chain tail and bump the tail anchor only when the
  // bytes actually landed: rolling after a failed append would make the next
  // event link to a tail that does not exist (a guaranteed broken chain),
  // and an anchor claiming a row that was never written would fail the next
  // verify. The cached size mirrors the file's post-append extent, which is
  // the freshness probe audit_prev_hash trusts.
  if ok {
    let crc = @core.crc32(@core.slice(body, 0, body.length() - 1))
    set_audit_chain_tail(path, @backend_native.file_size(path), crc)
    audit_anchor_bump(path, crc32_hex(crc))
  }
}

///|
/// Append a denial to the directory's audit log (`<dir>/AUDIT`, 6.3): the
/// actor (matched role or `unknown`) and the argument summary make denied
/// attempts attributable to a person and a time.
fn record_denied(dir : String, cmd : String, args : Array[String]) -> Unit {
  if !@backend_native.file_exists(dir + "/RBAC") {
    return
  }
  audit_log(dir, audit_actor(dir), cmd, "deny", audit_target(cmd, args, 3))
}

///|
/// Load the directory's QUOTA policy file (6.2); an empty array when the
/// file is absent (per-tenant quotas disabled). Malformed lines are skipped
/// like RBAC lines.
fn load_quota_rules(dir : String) -> Array[@core.QuotaRule] raise @io.IoError {
  if !@backend_native.file_exists(dir + "/QUOTA") {
    return []
  }
  let data = @backend_native.read_file(dir + "/QUOTA")
  let rules : Array[@core.QuotaRule] = []
  let mut start = 0
  let mut i = 0
  let mut lineno = 0
  while i <= data.length() {
    if i == data.length() || data.at(i).to_int() == 10 {
      let line = @core.slice(data, start, i)
      lineno = lineno + 1
      // Blank lines are skipped; anything else that fails to parse is a
      // broken configuration, not a removable rule — the old loader dropped
      // such lines silently, so one typo (`write-bytes=5o0`) disabled the
      // whole tenant cap while every later command kept running as if the
      // file were fine (and `quota` even reported the file as absent). Fail
      // loudly instead: the same typo can never be allowed to disable a
      // limit, which is exactly what parse_quota_line's contract promises.
      if line.length() > 0 {
        let mut blank = true
        for c in line {
          if c.to_int() != 32 && c.to_int() != 9 && c.to_int() != 13 {
            blank = false
            break
          }
        }
        if !blank {
          match @core.parse_quota_line(line) {
            Some(r) => rules.push(r)
            None =>
              raise @io.IoError::Invalid(
                "invalid QUOTA line " +
                lineno.to_string() +
                " in " +
                dir +
                "/QUOTA: \"" +
                bytes_to_string(line) +
                "\" (bad role/number, or write-bytes/storage-bytes below -1)",
              )
          }
        }
      }
      start = i + 1
    }
    i = i + 1
  }
  rules
}

///|
/// The role name behind MOONLOG_TOKEN, or None when the directory has no
/// RBAC file (open local mode) or the token matches no role.
fn current_role(dir : String) -> Bytes? {
  if !@backend_native.file_exists(dir + "/RBAC") {
    return None
  }
  let rules = load_rbac_rules(dir)
  let token = match @env.get_env_var("MOONLOG_TOKEN") {
    Some(t) => @utf8.encode(t)
    None => b""
  }
  match @core.rbac_find(rules, token) {
    Some(role) => Some(role.name)
    None => None
  }
}

///|
/// The quota rule governing this invocation: the MOONLOG_TOKEN role's rule,
/// else the reserved `default` rule, else None (no QUOTA file or no
/// applicable rule).
fn active_quota_rule(dir : String) -> @core.QuotaRule? raise @io.IoError {
  let rules = load_quota_rules(dir)
  if rules.length() == 0 {
    return None
  }
  let role = match current_role(dir) {
    Some(r) => r
    None => b""
  }
  @core.quota_for_role(rules, role)
}

///|
/// Filesystem-safe rendering of a role name for QUOTA_STATE and lock file
/// names: ASCII letters/digits and `-_.` pass through, everything else
/// (including `/`, which could escape the directory) becomes `_`; an empty
/// name becomes `_`.
fn sanitize_role_name(role : Bytes) -> String {
  let raw = bytes_to_string(role)
  let sb = StringBuilder()
  let mut changed = false
  for ch in raw {
    let c = ch.to_int()
    if (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      c == 45 ||
      c == 95 ||
      c == 46 {
      sb.write_char(ch)
    } else {
      changed = true
      sb.write_char('_')
    }
  }
  let mut out = sb.to_string()
  if out.length() == 0 {
    out = "_"
  }
  if out.length() > 100 {
    out = out.substring(start=0, end=100)
  }
  // Two role names that differ only in characters replaced by '_'
  // (`a/b` vs `a_b`) used to share one QUOTA_STATE ledger and one QLOCK slot
  // family, so one tenant's write window and concurrency cap throttled the
  // other. A stable suffix over the original bytes keeps them apart; names
  // that were already filename-safe keep their old path (no ledger reset).
  if changed {
    let mut h : Int64 = 5381
    for b in role {
      h = (h * 33 + b.to_int64()) % 1000000007
    }
    out = out + "-" + h.to_string()
  }
  out
}

///|
/// Total bytes of segment data files (`*.log`) in `dir` — the measure the
/// storage quota caps (6.2), matching what `retain_max_bytes` accounts.
/// Sidecars (index/keys/inv) and control files are excluded.
fn dir_log_bytes(dir : String) -> Int64 {
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let mut total : Int64 = 0
  for name in names {
    if name.has_suffix(".log") {
      let s = @backend_native.file_size(dir + "/" + name)
      if s > 0 {
        total = total + s
      }
    }
  }
  total
}

///|
/// Quota gate (6.2): returns the violation message when appending `incoming`
/// bytes would exceed the rule's storage share or the persisted write
/// window; None means admitted (nothing is persisted yet — pair with
/// `quota_record_write` once the data is actually accepted).

///|
/// The data scope attached to `role` in the directory's RBAC file (None when
/// RBAC is absent, the role is unscoped, or the name has no rule). Quota
/// storage is measured over this prefix, so one tenant's data never consumes
/// another tenant's storage budget.
fn role_scope(dir : String, role : Bytes) -> Bytes? {
  for r in load_rbac_rules(dir) {
    if r.name == role {
      return r.scope
    }
  }
  None
}

///|
/// Ledger path for a role's tenant storage: payload bytes (key+value) of
/// records whose keys fall inside the role's data scope.
fn quota_storage_path(dir : String, r : @core.QuotaRule) -> String {
  dir + "/QUOTA_STATE/" + sanitize_role_name(r.role) + ".storage"
}

///|
/// Payload bytes of records inside `scope` (None = whole directory): the
/// tenant storage measure. Append-only versions count, so compaction and
/// `quota --recalc` reduce it; segment headers/CRC/sidecars are excluded.
fn tenant_storage_bytes(dir : String, scope : Bytes?) -> Int64 {
  let log = open_log(dir) catch { _ => return 0 }
  let mut total : Int64 = 0
  ignore(
    log.for_each_while((0 : UInt64), log.next_offset(), rec => {
      if scope_allows_key(scope, rec.key) {
        total = total + (rec.key.length() + rec.value.length()).to_int64()
      }
      true
    }) catch {
      _ => ()
    },
  )
  close_log(log)
  total
}

///|
/// Current tenant storage usage from the persisted ledger; when the ledger is
/// missing (first write after enabling storage-bytes) the scope is scanned
/// once and the result is written back, so later writes stay O(1).
fn quota_storage_used(dir : String, r : @core.QuotaRule) -> Int64 {
  let path = quota_storage_path(dir, r)
  let data = @backend_native.read_file(path)
  let mut ledger : Int64 = -1
  if data.length() > 0 {
    for pair in @core.parse_kv_pairs(data) {
      if pair.0 == b"bytes" {
        let v = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
          _ => -1
        }
        if v >= (0 : Int64) {
          ledger = v
        }
      }
    }
  }
  if ledger >= 0 {
    return ledger
  }
  let used = tenant_storage_bytes(dir, role_scope(dir, r.role))
  ignore(@backend_native.ensure_dir(dir + "/QUOTA_STATE"))
  ignore(
    @backend_native.write_file(path, @utf8.encode("bytes=" + used.to_string())) catch {
      _ => ()
    },
  )
  used
}

///|

///|
/// Recompute storage ledgers without printing (after compaction/expiry, so a
/// spent ledger does not keep rejecting writes until the next manual recalc).
fn quota_recalc_storage_quiet(dir : String) -> Unit {
  // Maintenance callers (compact/ttl/purge/...) keep running on a broken
  // QUOTA file — the write pre-checks already fail loudly on the same file,
  // so the recalc only warns instead of failing the whole maintenance pass.
  let rules : Array[@core.QuotaRule] = load_quota_rules(dir) catch {
    e => {
      eprintln(
        "warning: QUOTA parse error, storage recalc skipped: " +
        io_error_text(e),
      )
      return
    }
  }
  for r in rules {
    if r.storage_bytes >= 0 {
      let used = tenant_storage_bytes(dir, role_scope(dir, r.role))
      ignore(@backend_native.ensure_dir(dir + "/QUOTA_STATE"))
      ignore(
        @backend_native.write_file(
          quota_storage_path(dir, r),
          @utf8.encode("bytes=" + used.to_string()),
        ) catch {
          _ => ()
        },
      )
    }
  }
}

///|
fn quota_recalc_storage(dir : String) -> Unit raise @io.IoError {
  let rules = load_quota_rules(dir)
  for r in rules {
    if r.storage_bytes >= 0 {
      let used = tenant_storage_bytes(dir, role_scope(dir, r.role))
      ignore(@backend_native.ensure_dir(dir + "/QUOTA_STATE"))
      ignore(
        @backend_native.write_file(
          quota_storage_path(dir, r),
          @utf8.encode("bytes=" + used.to_string()),
        ) catch {
          _ => ()
        },
      )
      println(
        "storage recalculated for role '" +
        bytes_to_string(r.role) +
        "': " +
        used.to_string() +
        " payload bytes",
      )
    }
  }
}

///|
fn quota_write_error(
  dir : String,
  rule : @core.QuotaRule?,
  incoming : Int64,
) -> String? raise @io.IoError {
  let r = match rule {
    Some(r) => r
    None => return None
  }
  if r.storage_bytes >= 0 {
    let used = quota_storage_used(dir, r)
    // Avoid the overflowing `used + incoming` sum; compare with the
    // remaining share instead.
    if used > r.storage_bytes || incoming > r.storage_bytes - used {
      audit_log(dir, bytes_to_string(r.role), "quota", "deny", "storage-bytes")
      return Some(
        "storage quota exceeded for role '" +
        bytes_to_string(r.role) +
        "': used " +
        used.to_string() +
        " + incoming " +
        incoming.to_string() +
        " > " +
        r.storage_bytes.to_string() +
        " payload bytes in scope (compact or raise storage-bytes; `quota --recalc` refreshes the ledger)",
      )
    }
  }
  if r.write_bytes >= 0 {
    let usage = quota_window_usage(dir, r)
    if !@core.quota_write_allows(usage, r.write_bytes, incoming) {
      audit_log(dir, bytes_to_string(r.role), "quota", "deny", "write-bytes")
      return Some(
        "write quota exceeded for role '" +
        bytes_to_string(r.role) +
        "': used " +
        usage.used.to_string() +
        " + incoming " +
        incoming.to_string() +
        " > " +
        r.write_bytes.to_string() +
        " bytes this window (slow down or raise write-bytes)",
      )
    }
  }
  None
}

///|
/// Current (window-reset applied) write usage for a rule's role.
fn quota_window_usage(dir : String, r : @core.QuotaRule) -> @core.QuotaUsage {
  let path = dir + "/QUOTA_STATE/" + sanitize_role_name(r.role) + ".write"
  match @core.parse_quota_usage(@backend_native.read_file(path)) {
    Some(u) => @core.quota_window_current(u, now_ms())
    None => { window_start: now_ms(), used: 0, }
  }
}

///|
/// Persist an admitted write's bytes into the invoking role's write-window
/// usage (6.2). Called only after the data is accepted, so rejected requests
/// never consume budget; a spent budget survives restarts (usage lives on
/// disk). Tenant *storage* is charged separately by data-scope ownership —
/// see `quota_charge_storage_keys`.
fn quota_record_write(
  dir : String,
  rule : @core.QuotaRule?,
  incoming : Int64,
) -> Unit raise @io.IoError {
  let r = match rule {
    Some(r) => r
    None => return
  }
  if r.write_bytes < 0 {
    return
  }
  ignore(@backend_native.ensure_dir(dir + "/QUOTA_STATE"))
  let path = dir + "/QUOTA_STATE/" + sanitize_role_name(r.role) + ".write"
  let usage = quota_window_usage(dir, r)
  let updated : @core.QuotaUsage = {
    window_start: usage.window_start,
    used: usage.used + incoming,
  }
  @backend_native.write_file(path, @core.encode_quota_usage(updated))
}

///|
/// Charge storage payload bytes to every tenant whose data scope owns the
/// written keys (6.2 third pass): the storage ledger measures the bytes that
/// live inside a scope regardless of which role appended them, which is the
/// same measure the recalculation pass scans. The previous incremental path
/// charged only the invoking role's own ledger, so an unscoped role's writes
/// into a tenant prefix stayed invisible until the next compact/recalc made
/// them jump in (ledger 11 → 20066 in the baseline smoke) — the two paths
/// disagreed and the tenant quota could be bypassed between recalcs.
fn quota_charge_storage_keys(
  dir : String,
  entries : Array[(Bytes, Int64)],
) -> Unit raise @io.IoError {
  if entries.length() == 0 {
    return
  }
  let rules = load_quota_rules(dir)
  let scoped : Array[@core.QuotaRule] = []
  for r in rules {
    if r.storage_bytes >= 0 {
      scoped.push(r)
    }
  }
  if scoped.length() == 0 {
    return
  }
  let deltas : Array[Int64] = Array::make(scoped.length(), (0 : Int64))
  let scopes : Array[Bytes?] = []
  for r in scoped {
    scopes.push(role_scope(dir, r.role))
  }
  for e in entries {
    let mut s = 0
    while s < scoped.length() {
      // Overlapping scopes all charge (the recalc scans each scope
      // independently, so this keeps the incremental measure aligned).
      if scope_allows_key(scopes[s], e.0) {
        deltas[s] = deltas[s] + e.1
      }
      s = s + 1
    }
  }
  let mut s = 0
  while s < scoped.length() {
    if deltas[s] > (0 : Int64) {
      let r = scoped[s]
      let path = quota_storage_path(dir, r)
      // Read the ledger directly: a missing ledger means the init scan in
      // `quota_storage_used` would run *after* this run's records already
      // landed, so the scan already includes this run's bytes and charging
      // `deltas[s]` on top double-counted them (k1 was charged 2x in the
      // smoke). A present ledger is pre-write state and takes the delta
      // normally.
      let data = @backend_native.read_file(path)
      let mut cur : Int64 = -1
      if data.length() > 0 {
        for pair in @core.parse_kv_pairs(data) {
          if pair.0 == b"bytes" {
            let v = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
              _ => -1
            }
            if v >= (0 : Int64) {
              cur = v
            }
          }
        }
      }
      let final_val = if cur >= (0 : Int64) {
        cur + deltas[s]
      } else {
        // Ledger missing: scan now (the writes are already on disk) and
        // seed the ledger with that, without adding this run's delta.
        tenant_storage_bytes(dir, scopes[s])
      }
      ignore(@backend_native.ensure_dir(dir + "/QUOTA_STATE"))
      ignore(
        @backend_native.write_file(
          path,
          @utf8.encode("bytes=" + final_val.to_string()),
        ) catch {
          _ => ()
        },
      )
    }
    s = s + 1
  }
}

///|
fn effective_ttl_policy(
  dir : String,
  policy : @core.TtlPolicy,
) -> @core.TtlPolicy raise @io.IoError {
  let rules = load_quota_rules(dir)
  if rules.length() == 0 {
    return policy
  }
  let scopes : Array[(Bytes, Bytes)] = []
  for r in load_rbac_rules(dir) {
    match r.scope {
      Some(s) => scopes.push((r.name, s))
      None => ()
    }
  }
  let extra = @core.quota_retain_prefix_rules(rules, scopes)
  if extra.length() == 0 {
    return policy
  }
  let all : Array[(Bytes, Bytes, Int64)] = []
  for r0 in policy.rules {
    all.push(r0)
  }
  for e in extra {
    all.push(e)
  }
  { default_days: policy.default_days, rules: all, }
}

///|
/// Acquire one tenant-level query slot (6.2): a non-blocking flock on
/// `QLOCK.<role>.<i>` with `i` below the tenant's `query-concurrent` quota,
/// retried until the lock timeout, so one busy tenant fails its own queries
/// instead of occupying the whole global pool.
fn acquire_tenant_query_slot(
  dir : String,
  role : Bytes,
  limit : Int32,
) -> Unit raise @io.IoError {
  let prefix = "QLOCK." + sanitize_role_name(role) + "."
  let deadline = now_ms() + lock_timeout_ms().to_int64()
  let mut idx = 0
  while true {
    let fd = @backend_native.try_named_lock(dir, prefix + idx.to_string())
    if fd >= 0 {
      return
    }
    idx = idx + 1
    if idx >= limit {
      if now_ms() >= deadline {
        raise @io.IoError::Invalid(
          "too many concurrent queries for tenant '" +
          bytes_to_string(role) +
          "' (limit " +
          limit.to_string() +
          "); wait for one to finish or raise its query-concurrent quota",
        )
      }
      idx = 0
      @backend_native.sleep_ms(20)
    }
  }
}

///|
/// Strip an ASCII-case-insensitive `Bearer ` prefix from an Authorization
/// header value; values without the prefix pass through unchanged.

///|
/// Apply the tenant query-concurrency quota (6.2) after the global slot: a
/// role's `query-concurrent` caps its own concurrent analysis commands, so one
/// tenant cannot monopolize the shared pool. Commands without a resolved role
/// fall back to the `default` rule.
fn acquire_tenant_query_quota(dir : String) -> Unit raise @io.IoError {
  let rules = load_quota_rules(dir)
  if rules.length() == 0 {
    return
  }
  let role = match current_role(dir) {
    Some(r) => r
    None => b""
  }
  match @core.quota_for_role(rules, role) {
    Some(rule) =>
      if rule.query_concurrent > 0 {
        acquire_tenant_query_slot(dir, role, rule.query_concurrent)
      }
    None => ()
  }
}

///|
fn http_bearer_token(authorization : Bytes) -> Bytes {
  let prefix = b"Bearer "
  if authorization.length() < prefix.length() {
    return authorization
  }
  let mut i = 0
  while i < prefix.length() {
    let c = authorization.at(i).to_int()
    let p = prefix.at(i).to_int()
    let hit = c == p ||
      (c >= 65 && c <= 90 && c + 32 == p) ||
      (c >= 97 && c <= 122 && c - 32 == p)
    if !hit {
      return authorization
    }
    i = i + 1
  }
  @core.slice(authorization, prefix.length(), authorization.length())
}

///|
/// Show the directory's per-tenant quota policy (6.2) and each limited
/// role's current write-window usage. Rules are edited directly in
/// `<dir>/QUOTA`.

///|
/// Parse one AUDIT JSONL line into `(ts, actor, action, decision, target)`.
/// Malformed or incomplete lines return None (the verifier counts them).
fn audit_parse(line : String) -> (Int64, String, String, String, String)? {
  let fields = @core.json_object_fields(@utf8.encode(line)) catch {
    _ => return None
  }
  let mut ts : Int64? = None
  let mut actor : String? = None
  let mut action : String? = None
  let mut decision : String? = None
  let mut target : String? = None
  for pair in fields {
    if pair.0 == b"ts" {
      let v = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch { _ => -1 }
      if v >= (0 : Int64) {
        ts = Some(v)
      }
    } else if pair.0 == b"actor" {
      actor = Some(@utf8.decode_lossy(pair.1))
    } else if pair.0 == b"action" {
      action = Some(@utf8.decode_lossy(pair.1))
    } else if pair.0 == b"decision" {
      decision = Some(@utf8.decode_lossy(pair.1))
    } else if pair.0 == b"target" {
      target = Some(@utf8.decode_lossy(pair.1))
    }
  }
  match (ts, actor, action, decision, target) {
    (Some(t), Some(a), Some(c), Some(d), Some(g)) => Some((t, a, c, d, g))
    _ => None
  }
}

///|
/// Split a file into non-empty lines (no newline retained).
fn audit_file_lines(path : String) -> Array[String] {
  let data = @backend_native.read_file(path)
  let out : Array[String] = []
  let n = data.length()
  let mut start = 0
  let mut i = 0
  while i <= n {
    if i == n || data.at(i).to_int() == 10 {
      if i > start {
        out.push(@utf8.decode_lossy(@core.slice(data, start, i)))
      }
      start = i + 1
    }
    i = i + 1
  }
  out
}

///|
/// Read AUDIT plus (with `all`) its rotated `AUDIT.N` siblings in oldest-first
/// order: the highest suffix is the oldest file, the live `AUDIT` is newest.
/// Returns the lines and the number of files read.
fn audit_read_lines(dir : String, all : Bool) -> (Array[String], Int32) {
  ignore(audit_path(dir))
  let out : Array[String] = []
  let mut files = 0
  if all {
    let names = @backend_native.list_dir(dir) catch { _ => [] }
    let rotated : Array[(Int32, String)] = []
    for n in names {
      if n.has_prefix("AUDIT.") {
        let s = @string.parse_int(n[6:n.length()].to_owned()) catch { _ => -1 }
        if s > 0 {
          rotated.push((s, n))
        }
      }
    }
    rotated.sort_by(fn(a, b) { b.0.compare(a.0) })
    for item in rotated {
      for line in audit_file_lines(dir + "/" + item.1) {
        out.push(line)
      }
      files = files + 1
    }
  }
  for line in audit_file_lines(dir + "/AUDIT") {
    out.push(line)
  }
  if @backend_native.file_exists(dir + "/AUDIT") {
    files = files + 1
  }
  (out, files)
}

///|
/// Walk one audit file's `prev` chain with statistics (6.3 fourth pass):
/// returns `(first broken row or -1, non-empty row count, CRC32 hex of the
/// last row)`. The last two feed the tail-anchor check — a chain links each
/// row to its predecessor, but it only proves what the surviving rows claim:
/// truncating the last N rows or rewriting the final row leaves every
/// remaining link valid, and the next append links to the rewritten row, so
/// the tampered state continues to verify. Rows without a `prev` field
/// (legacy events written before the chain existed) skip the check but still
/// feed the running CRC, so old trails stay verifiable as chained events
/// append after them.
fn audit_chain_stats(path : String) -> (Int32, Int64, String) {
  let data = @backend_native.read_file(path)
  let n = data.length()
  let mut expected = "00000000"
  let mut idx : Int32 = 0
  let mut last_hex = "00000000"
  let mut start = 0
  while start < n {
    let mut e = start
    while e < n && data.at(e).to_int() != 10 {
      e = e + 1
    }
    if e == start {
      start = start + 1
      continue
    }
    idx = idx + 1
    let row = @core.slice(data, start, e)
    let fields = @core.json_object_fields(row) catch { _ => [] }
    let mut row_prev : String? = None
    for pair in fields {
      if pair.0 == b"prev" {
        row_prev = Some(@utf8.decode_lossy(pair.1))
      }
    }
    match row_prev {
      Some(p) => if p != expected { return (idx, idx.to_int64(), last_hex) }
      None => ()
    }
    expected = crc32_hex(@core.crc32(row))
    last_hex = expected
    start = e + 1
  }
  (-1, idx.to_int64(), last_hex)
}

///|
/// Chain-only walk (the historical entry point): -1 when every link holds,
/// else the 1-based index of the first row whose `prev` does not match the
/// running CRC32 of the preceding row.
fn audit_chain_check_file(path : String) -> Int32 {
  audit_chain_stats(path).0
}

///|
/// Tail anchor for the live operation-audit trail (6.3 fourth pass):
/// the chain's `prev` links only anchor a row to its predecessor — a chain
/// head of `00000000` pins the beginning of the file, nothing pins the end.
/// `AUDIT.head` is an append-only pin log: one `size=<bytes> tail=<crc>`
/// line per append, where size is the trail's extent right after that
/// append and tail is the CRC of the row ending there. `audit --verify`
/// re-derives every pin, so the trail cannot shrink (truncation) and no
/// already-pinned row can be rewritten without the check failing — and
/// because the pin log is append-only, a later legitimate append never
/// washes out evidence of an earlier tamper (a single overwrite-anchor
/// would: the verify command's own audit event would re-pin over it).
/// The byte offset beats a row count: the size is read straight off the
/// file after the append (O(1), no arithmetic to drift), and a row appended
/// by a foreign writer that does not pin only ever moves the file *past*
/// the last pin — the safe direction verify reports as lag. The head file
/// travels with backups (the `AUDIT.*` name family is carried by
/// is_backup_file) and its rotated siblings (`AUDIT.N.head`) follow their
/// trail on rotation. The TTL trail deliberately has no anchor (its walk
/// stays row-relative).
fn audit_anchor_path(base : String) -> String {
  base + ".head"
}

///|
/// Parse `<AUDIT>.head` (or a rotated sibling's) into its pin sequence
/// `(size, tail_hex)` in append order; empty when the file is absent.
/// Malformed lines are skipped — the remaining pins still verify, and a
/// head file so broken that no pin survives reads as absent (verify reports
/// the trail as unpinned rather than inventing a failure it cannot locate).
fn audit_anchor_pins(base : String) -> Array[(Int64, String)] {
  let path = audit_anchor_path(base)
  if !@backend_native.file_exists(path) {
    return []
  }
  let data = @backend_native.read_file(path)
  let n = data.length()
  let pins : Array[(Int64, String)] = []
  let mut start = 0
  while start < n {
    let mut e = start
    while e < n && data.at(e).to_int() != 10 {
      e = e + 1
    }
    if e > start {
      let mut size : Int64 = -1L
      let mut tail = ""
      for pair in @core.parse_kv_pairs(@core.slice(data, start, e)) {
        if pair.0 == b"size" {
          size = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
            _ => -1L
          }
        } else if pair.0 == b"tail" {
          tail = @utf8.decode_lossy(pair.1)
        }
      }
      if size >= 0 && tail.length() == 8 {
        pins.push((size, tail))
      }
    }
    start = e + 1
  }
  pins
}

///|
/// CRC32 hex of the row that ends at byte offset `size` in an audit trail:
/// a pin records the file extent right after an append, so that offset is
/// the appended row's trailing newline. A file that grew past the pin pins
/// the same row; a file where the offset is no longer a row end (bytes
/// inserted/deleted) pins nothing — exactly the tampering evidence.
/// Returns "" when `size` is out of range or not at a row boundary.
fn audit_anchor_pinned_crc(data : Bytes, size : Int64) -> String {
  let n = size.to_int()
  if n <= 0 || n > data.length() {
    return ""
  }
  if data.at(n - 1).to_int() != 10 {
    return ""
  }
  let mut start = n - 1
  while start > 0 && data.at(start - 1).to_int() != 10 {
    start = start - 1
  }
  crc32_hex(@core.crc32(@core.slice(data, start, n - 1)))
}

///|
/// Non-empty rows after the last pinned offset — the lag a verify shows
/// when the file grew past the anchor (a foreign writer appending without
/// pinning, or the crash window between the trail append and its pin).
/// Returns -1 when `size` is past the file (the trail shrank under the pin
/// log — truncation).
fn audit_anchor_lag_rows(data : Bytes, size : Int64) -> Int64 {
  let n = data.length()
  let mut start = size.to_int()
  if start > n {
    return -1L
  }
  let mut rows : Int64 = 0L
  while start < n {
    let mut e = start
    while e < n && data.at(e).to_int() != 10 {
      e = e + 1
    }
    if e > start {
      rows = rows + 1L
    }
    start = e + 1
  }
  rows
}

///|
/// Pin the trail after a successful append: one line into the append-only
/// pin log with the file's extent right now (read off the file, exact even
/// when earlier pins lag behind) and the new last row's CRC. O_APPEND keeps
/// concurrent pinners atomic, and the size can only be read at or beyond
/// the previous pin, so racing appenders can only leave pins *behind* the
/// file (verify reports the lag) — a pin ahead of the file means bytes went
/// missing. Best effort, same as the append itself.
fn audit_anchor_bump(base : String, tail_hex : String) -> Unit {
  let size = @backend_native.file_size(base)
  if size < 0 {
    return
  }
  let text = "size=" + size.to_string() + " tail=" + tail_hex + "\n"
  ignore(
    @backend_native.append_file(audit_anchor_path(base), @utf8.encode(text)) catch {
      _ => ()
    },
  )
}

///|
/// Audit trail query (6.3): filter AUDIT events by actor/action/decision and
/// event-time window, newest first. `--json` prints the original JSONL lines
/// (machine-readable), text mode renders ts/actor/action/decision/target.
/// `--all` includes rotated `AUDIT.N`; `--verify` reports valid/invalid lines
/// and the covered time range; `--rotate --keep N` moves the live file to
/// AUDIT.1 and prunes older rotations (the rotation itself is audited).
fn cmd_audit(
  dir : String,
  actor_f : String?,
  action_f : String?,
  decision_f : String?,
  since : String?,
  until : String?,
  limit : String?,
  json : Bool,
  all : Bool,
  verify : Bool,
  rotate : Bool,
  keep : String?,
) -> Unit raise @io.IoError {
  ignore(audit_path(dir))
  if rotate {
    let keep_n = match keep {
      Some(s) =>
        @string.parse_int(s) catch {
          _ => raise @io.IoError::Invalid("invalid keep: " + s)
        }
      None => 5
    }
    if keep_n < 1 {
      raise @io.IoError::Invalid("keep must be >= 1")
    }
    run_locked(dir, true, () => {
      audit_rotate_locked(dir, keep_n)
      println("rotated: AUDIT -> AUDIT.1 (keep " + keep_n.to_string() + ")")
    })
    return
  }
  let limit_n = match limit {
    Some(s) =>
      @string.parse_int(s) catch {
        _ => raise @io.IoError::Invalid("invalid limit: " + s)
      }
    None => 200
  }
  let since_ts : Int64? = match since {
    Some(s) => Some(parse_ts_arg("since", s))
    None => None
  }
  let until_ts : Int64? = match until {
    Some(s) => Some(parse_ts_arg("until", s))
    None => None
  }
  let (raw_lines, files) = audit_read_lines(dir, all)
  let matched : Array[(String, Int64, String, String, String, String)] = []
  let mut total = 0
  let mut valid = 0
  let mut invalid = 0
  let mut earliest : Int64 = -1
  let mut latest : Int64 = -1
  for line in raw_lines {
    total = total + 1
    match audit_parse(line) {
      Some((ts, actor, action, decision, target)) => {
        valid = valid + 1
        if earliest < 0 || ts < earliest {
          earliest = ts
        }
        if ts > latest {
          latest = ts
        }
        if !verify {
          let ok_actor = match actor_f {
            Some(a) => actor == a
            None => true
          }
          let ok_action = match action_f {
            Some(a) => action == a
            None => true
          }
          let ok_decision = match decision_f {
            Some(d) => decision == d
            None => true
          }
          let mut ok_time = true
          match since_ts {
            Some(t) => if ts < t { ok_time = false }
            None => ()
          }
          match until_ts {
            Some(t) => if ts > t { ok_time = false }
            None => ()
          }
          if ok_actor && ok_action && ok_decision && ok_time {
            matched.push((line, ts, actor, action, decision, target))
          }
        }
      }
      None => invalid = invalid + 1
    }
  }
  if verify {
    // 6.3 third pass: chain integrity — walk every reported file's `prev`
    // links, so a removed/inserted/rewritten middle row is flagged even
    // though it stays valid JSON (the line-level valid/invalid counts above
    // cannot see it).
    let chain_paths : Array[String] = []
    if all {
      let names = @backend_native.list_dir(dir) catch { _ => [] }
      let rotated : Array[(Int32, String)] = []
      for n in names {
        if n.has_prefix("AUDIT.") {
          let s = @string.parse_int(n[6:n.length()].to_owned()) catch {
            _ => -1
          }
          if s >= 1 {
            rotated.push((s, dir + "/" + n))
          }
        }
      }
      rotated.sort_by(fn(a, b) { b.0.compare(a.0) })
      for item in rotated {
        chain_paths.push(item.1)
      }
    }
    if @backend_native.file_exists(audit_path(dir)) {
      chain_paths.push(audit_path(dir))
    }
    let mut chain_ok = true
    let mut chain_where = ""
    // Tail anchor (6.3 fourth pass): the live trail's AUDIT.head pins the
    // row count and the last row's CRC as of the last append, so truncating
    // the tail or rewriting the final row fails verify even though every
    // remaining link holds. Rotated siblings are closed trails — they never
    // grow again and their anchor state belongs to the live file — so only
    // the live trail is anchor-checked.
    let live = audit_path(dir)
    let mut anchor_state = "absent"
    let mut anchor_bytes : Int64 = -1L
    let mut anchor_lag : Int64 = -1L
    for p in chain_paths {
      if p == live {
        let (broken, actual_rows, tail_hex) = audit_chain_stats(p)
        if broken >= 0 {
          chain_ok = false
          chain_where = p + "#" + broken.to_string()
        } else if @backend_native.file_exists(audit_anchor_path(p)) {
          let pins = audit_anchor_pins(p)
          if pins.length() == 0 {
            anchor_state = "unreadable"
            chain_ok = false
            chain_where = p + "#anchor"
          } else {
            let data = @backend_native.read_file(p)
            anchor_state = "anchored"
            anchor_lag = 0L
            let mut k = 0
            while k < pins.length() {
              let (size, tail) = pins[k]
              anchor_bytes = size
              let pinned = audit_anchor_pinned_crc(data, size)
              if pinned != tail {
                // "" means the pinned offset is out of range (the trail was
                // truncated) or no longer a row end (bytes inserted, or the
                // pinned row rewritten in place); any other mismatch means
                // the row ending there was replaced. Because the pin log is
                // append-only, later events never wash an earlier pin out —
                // a tamper stays provable no matter how much is appended
                // after it.
                anchor_state = if data.length() < size.to_int() {
                  "truncated"
                } else {
                  "mismatch"
                }
                chain_ok = false
                chain_where = p + "#anchor@" + (k + 1).to_string()
                break
              }
              k = k + 1
            }
            if anchor_state == "anchored" {
              anchor_lag = audit_anchor_lag_rows(
                data,
                pins[pins.length() - 1].0,
              )
            }
          }
        }
        ignore(actual_rows)
        ignore(tail_hex)
      } else {
        let broken = audit_chain_check_file(p)
        if broken >= 0 {
          chain_ok = false
          chain_where = p + "#" + broken.to_string()
        } else if @backend_native.file_exists(audit_anchor_path(p)) {
          // Rotated trails are closed but still tamper-evident: their pin
          // log (AUDIT.N.head, carried over on rotation) pins each row-end
          // CRC, so rewriting or truncating the archived tail must fail
          // verify even though no later row links to it. Only checking the
          // live file's anchor let an attacker rewrite the last archived
          // event (who did what) and still get chain=ok / exit 0.
          let pins = audit_anchor_pins(p)
          if pins.length() == 0 {
            chain_ok = false
            chain_where = p + "#anchor"
          } else {
            let data = @backend_native.read_file(p)
            let mut k = 0
            while k < pins.length() {
              let (size, tail) = pins[k]
              let pinned = audit_anchor_pinned_crc(data, size)
              if pinned != tail {
                chain_ok = false
                chain_where = p + "#anchor@" + (k + 1).to_string()
                break
              }
              k = k + 1
            }
          }
        }
      }
    }
    if json {
      println(
        "{\"files\":" +
        files.to_string() +
        ",\"events\":" +
        total.to_string() +
        ",\"valid\":" +
        valid.to_string() +
        ",\"invalid\":" +
        invalid.to_string() +
        ",\"earliest_ms\":" +
        earliest.to_string() +
        ",\"latest_ms\":" +
        latest.to_string() +
        ",\"chain_ok\":" +
        (if chain_ok { "true" } else { "false" }) +
        ",\"anchor\":\"" +
        anchor_state +
        "\",\"anchor_bytes\":" +
        anchor_bytes.to_string() +
        ",\"anchor_lag\":" +
        anchor_lag.to_string() +
        ",\"chain_broken\":\"" +
        chain_where +
        "\"}",
      )
    } else {
      println(
        "audit verify: files=" +
        files.to_string() +
        " events=" +
        total.to_string() +
        " valid=" +
        valid.to_string() +
        " invalid=" +
        invalid.to_string() +
        " range=" +
        (if earliest >= 0 {
          @core.format_utc(earliest, "minute") +
          ".." +
          @core.format_utc(latest, "minute")
        } else {
          "empty"
        }) +
        " chain=" +
        (if chain_ok { "ok" } else { "broken(" + chain_where + ")" }) +
        " tail=" +
        (if anchor_state == "anchored" {
          if anchor_lag > (0 : Int64) {
            "anchored(lag " + anchor_lag.to_string() + " events)"
          } else {
            "anchored"
          }
        } else if anchor_state == "mismatch" {
          "mismatch(anchor " + anchor_bytes.to_string() + " bytes)"
        } else if anchor_state == "truncated" {
          "truncated(anchor " + anchor_bytes.to_string() + " bytes)"
        } else if anchor_state == "unreadable" {
          "unreadable"
        } else {
          "absent"
        }),
      )
    }
    // A tamper-evident verifier must be scriptable: a broken chain, a
    // malformed row or an anchor mismatch used to print and still exit 0, so
    // CI / on-call checks could never fail on a rewritten audit trail.
    if invalid > 0 || !chain_ok {
      @backend_native.exit_process(1)
    }
    return
  }
  let start = if limit_n >= 0 && matched.length() > limit_n {
    matched.length() - limit_n
  } else {
    0
  }
  let mut i = matched.length() - 1
  while i >= start {
    let item = matched[i]
    if json {
      println(item.0)
    } else {
      println(
        @core.format_utc(item.1, "minute") +
        " " +
        item.1.to_string() +
        " actor=" +
        item.2 +
        " action=" +
        item.3 +
        " decision=" +
        item.4 +
        " target=" +
        item.5,
      )
    }
    i = i - 1
  }
  // 6.3 third pass: the tail note used to pollute `--json` stdout (same
  // channel bug M160/M201 fixed for query/trend) — send it to stderr so the
  // JSON stream stays parseable end to end.
  if !json {
    println(
      "(" +
      total.to_string() +
      " events, " +
      (matched.length() - start).to_string() +
      " shown" +
      (if invalid > 0 { ", invalid=" + invalid.to_string() } else { "" }) +
      (if all { ", all rotations" } else { "" }) +
      ")",
    )
  } else {
    eprintln(
      "(" +
      total.to_string() +
      " events, " +
      (matched.length() - start).to_string() +
      " shown" +
      (if invalid > 0 { ", invalid=" + invalid.to_string() } else { "" }) +
      (if all { ", all rotations" } else { "" }) +
      ")",
    )
  }
}

///|
fn cmd_quota(
  dir : String,
  recalc : Bool,
  json : Bool,
) -> Unit raise @io.IoError {
  if recalc {
    quota_recalc_storage(dir)
  }
  let rules = load_quota_rules(dir)
  if rules.length() == 0 {
    if json {
      println(
        "{\"roles\":[],\"directory_payload_bytes\":" +
        tenant_storage_bytes(dir, (None : Bytes?)).to_string() +
        "}",
      )
      return
    }
    println(
      "no quota policy: " +
      dir +
      "/QUOTA absent — per-tenant limits (write/storage/query-concurrent/retain-days) are disabled",
    )
    return
  }
  if json {
    // Machine-readable view: unlimited is -1, usage fields appear only for
    // the dimensions the rule actually meters (same shape as the text lines).
    let sb = StringBuilder()
    sb.write_string("{\"roles\":[")
    let mut first = true
    for r in rules {
      if !first {
        sb.write_string(",")
      }
      first = false
      sb.write_string(
        "{\"role\":\"" + json_escape_str(bytes_to_string(r.role)) + "\"",
      )
      sb.write_string(",\"write_bytes\":" + r.write_bytes.to_string())
      sb.write_string(",\"storage_bytes\":" + r.storage_bytes.to_string())
      sb.write_string(",\"query_concurrent\":" + r.query_concurrent.to_string())
      sb.write_string(",\"retain_days\":" + r.retain_days.to_string())
      if r.write_bytes >= 0 {
        sb.write_string(
          ",\"used\":" + quota_window_usage(dir, r).used.to_string(),
        )
      }
      if r.storage_bytes >= 0 {
        sb.write_string(
          ",\"storage_used\":" + quota_storage_used(dir, r).to_string(),
        )
      }
      sb.write_string("}")
    }
    sb.write_string("]")
    sb.write_string(
      ",\"directory_payload_bytes\":" +
      tenant_storage_bytes(dir, (None : Bytes?)).to_string() +
      "}",
    )
    println(sb.to_string())
    return
  }
  for r in rules {
    let write_s = if r.write_bytes < 0 {
      "unlimited"
    } else {
      r.write_bytes.to_string()
    }
    let storage_s = if r.storage_bytes < 0 {
      "unlimited"
    } else {
      r.storage_bytes.to_string()
    }
    let conc_s = if r.query_concurrent > 0 {
      r.query_concurrent.to_string()
    } else {
      "global-only"
    }
    let retain_s = if r.retain_days < 0 {
      "no-override"
    } else {
      r.retain_days.to_string()
    }
    let line = "role=" +
      bytes_to_string(r.role) +
      " write-bytes=" +
      write_s +
      " storage-bytes=" +
      storage_s +
      " query-concurrent=" +
      conc_s +
      " retain-days=" +
      retain_s +
      (if r.write_bytes >= 0 {
        " used=" + quota_window_usage(dir, r).used.to_string()
      } else {
        ""
      }) +
      (if r.storage_bytes >= 0 {
        " storage-used=" + quota_storage_used(dir, r).to_string()
      } else {
        ""
      })
    println(line)
  }
  println(
    "directory payload bytes (all scopes): " +
    tenant_storage_bytes(dir, (None : Bytes?)).to_string(),
  )
}

///|
/// Mask a token for display: keep at most the last four characters.
fn mask_token(token : String) -> String {
  let n = token.length()
  if n <= 4 {
    "****"
  } else {
    "****" + token[n - 4:n].to_owned()
  }
}

///|
/// Join an allow list back into `a,b,c` text.
fn allow_text(allow : Array[Bytes]) -> String {
  let sb = StringBuilder()
  let mut first = true
  for a in allow {
    if !first {
      sb.write_string(",")
    }
    first = false
    sb.write_string(bytes_to_string(a))
  }
  sb.to_string()
}

///|
/// One RBAC field must be a single word: the rule file is space-separated, so
/// an embedded space truncates the value and a newline injects a whole forged
/// role line. An empty token is refused too — a credential-less role can
/// never be claimed, and `scope=` used to silently become unrestricted.
fn rbac_field_clean(v : String) -> Bool {
  let b = @utf8.encode(v)
  !(@core.bytes_contains(b, b" ") ||
  @core.bytes_contains(b, b"\t") ||
  @core.bytes_contains(b, b"\n") ||
  @core.bytes_contains(b, b"\r"))
}

///|
/// Manage the directory's RBAC rules. `init <token>` bootstraps an admin role;
/// `add <name> <token> <allow>` appends a role (allow is a comma list or `*`);
/// `list` prints roles with masked tokens; `remove <name>` deletes one;
/// `check <command>` reports whether the current MOONLOG_TOKEN may run it.
fn cmd_rbac(
  dir : String,
  sub : String,
  args : Array[String],
  start : Int32,
) -> Unit raise @io.IoError {
  ignore(@backend_native.ensure_dir(dir))
  if sub == "init" {
    if args.length() <= start {
      raise @io.IoError::Invalid("usage: rbac <dir> init <token>")
    }
    let token = args[start]
    if token.length() == 0 || !rbac_field_clean(token) {
      raise @io.IoError::Invalid(
        "token must be a single non-empty value without whitespace",
      )
    }
    let path = dir + "/RBAC"
    if @backend_native.file_exists(path) {
      raise @io.IoError::Invalid("RBAC already initialized: " + path)
    }
    @backend_native.write_file(
      path,
      @utf8.encode("role=admin token=" + token + " allow=*\n"),
    )
    println("rbac initialized: admin role created (token hidden)")
  } else if sub == "add" {
    if args.length() < start + 3 {
      raise @io.IoError::Invalid(
        "usage: rbac <dir> add <name> <token> <allow> [scope=<prefix>]",
      )
    }
    let name = args[start]
    let token = args[start + 1]
    let allow = args[start + 2]
    if name.length() == 0 || !rbac_field_clean(name) {
      raise @io.IoError::Invalid("role name must be a single non-empty word")
    }
    if token.length() == 0 || !rbac_field_clean(token) {
      raise @io.IoError::Invalid(
        "token must be a single non-empty value without whitespace",
      )
    }
    if allow.length() == 0 || !rbac_field_clean(allow) {
      raise @io.IoError::Invalid(
        "allow list must be a comma list without whitespace",
      )
    }
    // Optional data scope (6.1): restricts the role to keys with that prefix;
    // 6.2 also uses it to bind per-tenant retain-days overrides. An empty
    // prefix used to parse as "unrestricted" (and bypass the whole-index
    // denial); only an omitted scope/`scope=*` may be unrestricted.
    let scope_line = if args.length() > start + 3 &&
      args[start + 3].has_prefix("scope=") {
      let sv = args[start + 3].substring(start=6, end=args[start + 3].length())
      if sv.length() == 0 {
        raise @io.IoError::Invalid(
          "scope prefix must not be empty (omit scope for the whole index, or use scope=*)",
        )
      }
      if sv != "*" && !rbac_field_clean(sv) {
        raise @io.IoError::Invalid("scope prefix must not contain whitespace")
      }
      " " + args[start + 3]
    } else {
      ""
    }
    let rules = load_rbac_rules(dir)
    for r in rules {
      if r.name == @utf8.encode(name) {
        raise @io.IoError::Invalid("role already exists: " + name)
      }
      if r.token == @utf8.encode(token) {
        raise @io.IoError::Invalid(
          "token is already assigned to role " + bytes_to_string(r.name),
        )
      }
    }
    let path = dir + "/RBAC"
    let existing = @backend_native.read_file(path)
    @backend_native.write_file(
      path,
      existing +
      @utf8.encode(
        "role=" +
        name +
        " token=" +
        token +
        " allow=" +
        allow +
        scope_line +
        "\n",
      ),
    )
    println("role added: " + name)
  } else if sub == "list" {
    let rules = load_rbac_rules(dir)
    for r in rules {
      println(
        "role=" +
        bytes_to_string(r.name) +
        " allow=" +
        allow_text(r.allow) +
        " scope=" +
        (match r.scope {
          Some(s) => bytes_to_string(s)
          None => "*"
        }) +
        " token=" +
        mask_token(bytes_to_string(r.token)),
      )
    }
    println("(" + rules.length().to_string() + " roles)")
  } else if sub == "remove" {
    if args.length() <= start {
      raise @io.IoError::Invalid("usage: rbac <dir> remove <name>")
    }
    let name = @utf8.encode(args[start])
    let rules = load_rbac_rules(dir)
    let buf = @buffer.Buffer::Buffer()
    for r in rules {
      if r.name != name {
        buf.write_bytes(
          @utf8.encode(
            "role=" +
            bytes_to_string(r.name) +
            " token=" +
            bytes_to_string(r.token) +
            " allow=" +
            allow_text(r.allow) +
            (match r.scope {
              Some(s) => " scope=" + bytes_to_string(s)
              None => ""
            }) +
            "\n",
          ),
        )
      }
    }
    @backend_native.write_file(dir + "/RBAC", buf.to_bytes())
    println("role removed: " + args[start])
  } else if sub == "check" {
    if args.length() <= start {
      raise @io.IoError::Invalid("usage: rbac <dir> check <command>")
    }
    let command = args[start]
    if rbac_check(dir, command) {
      if args.length() > start + 1 {
        let key = @utf8.encode(args[start + 1])
        if scope_allows_key(active_scope(dir), key) {
          println("allowed: " + command + " " + args[start + 1])
        } else {
          println("denied: " + command + " " + args[start + 1] + " (scope)")
        }
      } else {
        println("allowed: " + command)
      }
    } else {
      println("denied: " + command)
    }
  } else {
    raise @io.IoError::Invalid(
      "unknown rbac action: " + sub + " (init|add|list|remove|check)",
    )
  }
}

///|
/// Fixed 128-byte payload used by the write benchmark.
fn make_bench_value() -> Bytes {
  let chunk = b"0123456789abcdef0123456789abcdef"
  let mut v : Bytes = b""
  while v.length() < 128 {
    v = v + chunk
  }
  @core.slice(v, 0, 128)
}

///|
/// Encode `prefix` + decimal `idx` straight into a byte buffer for the write
/// benchmark: one allocation and in-place digit writes, instead of a
/// `String` concatenation plus UTF-8 re-encoding per record.
fn bench_key(prefix : Bytes, idx : Int64) -> Bytes {
  let mut digits = 1
  let mut v = idx
  while v >= (10 : Int64) {
    v = v / 10
    digits = digits + 1
  }
  let total = prefix.length() + digits
  let arr = FixedArray::make(total, b'\x00')
  arr.blit_from_bytes(0, prefix, 0, prefix.length())
  let mut n = idx
  let mut pos = total - 1
  if n == (0 : Int64) {
    arr[pos] = b'0'
  }
  while n > (0 : Int64) {
    arr[pos] = (48 + (n % 10).to_int()).to_byte()
    n = n / 10
    pos = pos - 1
  }
  arr.unsafe_reinterpret_as_bytes()
}

///|
/// Bulk-write benchmark: append `count` records in batches of `--batch`
/// (default 1000) under the given `--sync` policy, report throughput, then
/// reopen the directory and verify that every record survived (exact count,
/// contiguous offsets, clean fast fsck). Use an empty directory — the
/// verification expects exactly `count` records.
fn cmd_bench_write(
  dir : String,
  count_str : String,
  batch_str : String?,
  sync_str : String?,
  warmup_str : String?,
  prefix : String,
  target_qps_str : String?,
) -> Unit raise @io.IoError {
  let total = @string.parse_int64(count_str) catch {
    _ => raise @io.IoError::Invalid("invalid count: " + count_str)
  }
  let batch_n : Int64 = match batch_str {
    Some(s) =>
      @string.parse_int64(s) catch {
        _ => raise @io.IoError::Invalid("invalid batch: " + s)
      }
    None => 1000
  }
  if total <= (0 : Int64) || batch_n <= (0 : Int64) {
    raise @io.IoError::Invalid("count and batch must be positive")
  }
  let sync = match sync_str {
    Some("always") => @log.SyncPolicy::Always
    Some("never") => @log.SyncPolicy::Never
    Some("batch") => @log.SyncPolicy::Batch
    Some(other) =>
      raise @io.IoError::Invalid(
        "invalid sync: " + other + " (always|batch|never)",
      )
    None => @log.SyncPolicy::Batch
  }
  let sync_label = if sync is @log.SyncPolicy::Always {
    "always"
  } else if sync is @log.SyncPolicy::Never {
    "never"
  } else {
    "batch"
  }
  let value = make_bench_value()
  let prefix_bytes = @utf8.encode(prefix)
  // Optional warm-up: write N records before starting the clock to report
  // steady-state throughput. Default 0 times the whole load. The clock always
  // stops before the final durability flush, which is reported separately.
  let warmup_n : Int64 = match warmup_str {
    Some(s) =>
      @string.parse_int64(s) catch {
        _ => raise @io.IoError::Invalid("invalid warmup: " + s)
      }
    None => (0 : Int64)
  }
  let warmup = if warmup_n < (0 : Int64) {
    (0 : Int64)
  } else if warmup_n >= total {
    if total > (1 : Int64) {
      total - (1 : Int64)
    } else {
      (0 : Int64)
    }
  } else {
    warmup_n
  }
  // Optional acceptance target (1.2): a throughput number the run must reach.
  // 0 means "report only". Checked after the lossless verification, so a run
  // reports both dimensions before exiting non-zero.
  let target_qps : Int64 = match target_qps_str {
    Some(s) =>
      @string.parse_int64(s) catch {
        _ => raise @io.IoError::Invalid("invalid target-qps: " + s)
      }
    None => (0 : Int64)
  }
  if target_qps < (0 : Int64) {
    raise @io.IoError::Invalid("target-qps must be >= 0")
  }
  // 6.2 third pass: the benchmark writes through its own append loop, not
  // the quota-checked ingest paths — pre-check the estimated payload and
  // record the actual bytes afterwards, or an open-mode `default` budget
  // could be bypassed by a single bench run.
  let rule = active_quota_rule(dir)
  let per_record : Int64 = (prefix_bytes.length() + value.length() + 24).to_int64()
  match quota_write_error(dir, rule, (total + warmup) * per_record) {
    Some(msg) => raise @io.IoError::Invalid(msg)
    None => ()
  }
  let mut run_start = now_ms()
  let mut run_end = run_start
  run_locked(dir, true, () => {
    let log = @backend_native.open_log_dir(dir, ROLL_SIZE, sync~)
    let ts = now_ms()
    let mut written : Int64 = 0
    while written < warmup {
      let remaining = warmup - written
      let n = if remaining < batch_n { remaining } else { batch_n }
      let records : Array[(Bytes, Bytes, Int64)] = []
      let mut i : Int64 = 0
      while i < n {
        let idx = written + i
        records.push((bench_key(prefix_bytes, idx), value, ts + idx))
        i = i + 1
      }
      ignore(log.append_batch(records))
      written = written + n
    }
    // Persist the warm-up load before starting the clock: otherwise the final
    // flush would fold every warm-up segment's fsync into the timed window.
    log.flush()
    run_start = now_ms()
    while written < total {
      let n = if total - written < batch_n { total - written } else { batch_n }
      let records : Array[(Bytes, Bytes, Int64)] = []
      let mut i : Int64 = 0
      while i < n {
        let idx = written + i
        records.push((bench_key(prefix_bytes, idx), value, ts + idx))
        i = i + 1
      }
      ignore(log.append_batch(records))
      written = written + n
    }
    // Stop the clock before the final durability flush: that flush covers the
    // whole run (including warm-up segments), so folding it into the timed
    // window under-reports throughput, especially for a small timed window.
    run_end = now_ms()
    log.flush()
    @backend_native.flush_meta(dir, log)
    close_log(log)
    quota_record_write(dir, rule, written * per_record)
    quota_charge_storage_keys(dir, [
      (
        prefix_bytes,
        written * (prefix_bytes.length() + value.length()).to_int64(),
      ),
    ])
  })
  let elapsed = run_end - run_start
  let flush_ms = now_ms() - run_end
  let timed_n = total - warmup
  let qps = if elapsed > (0 : Int64) {
    timed_n * 1000 / elapsed
  } else {
    timed_n * 1000
  }
  println(
    "wrote " +
    timed_n.to_string() +
    " timed records (+" +
    warmup.to_string() +
    " warm-up) in " +
    elapsed.to_string() +
    " ms (" +
    qps.to_string() +
    " records/s), final flush " +
    flush_ms.to_string() +
    " ms, batch " +
    batch_n.to_string() +
    ", sync " +
    sync_label,
  )
  // Two-phase check: the writer closed the directory; reopening here proves
  // the batch persisted with no loss.
  let mut lossless = true
  run_locked(dir, false, () => {
    let log = open_log(dir)
    let recs = log.scan() catch { _ => panic() }
    let count = recs.length().to_int64()
    let mut continuous = count == total
    let mut i = 0
    while i < recs.length() {
      if recs[i].offset != i.to_uint64() {
        continuous = false
      }
      i = i + 1
    }
    let report = log.verify_fast()
    let ok = continuous &&
      report.first_bad_offset is None &&
      report.first_bad_checksum is None
    println(
      "verify: records " +
      count.to_string() +
      " (expected " +
      total.to_string() +
      "), continuous " +
      continuous.to_string() +
      ", " +
      (if ok { "ok (no loss)" } else { "FAILED" }),
    )
    close_log(log)
    lossless = ok
  })
  // The acceptance target is checked only after the lossless verification, so
  // one run reports both dimensions before exiting non-zero (1.2: a throughput
  // number is only meaningful when nothing was lost).
  let target_ok = target_qps <= (0 : Int64) || qps >= target_qps
  if target_qps > (0 : Int64) {
    println(
      "target: " +
      target_qps.to_string() +
      " records/s -> " +
      (if target_ok { "PASS" } else { "FAIL" }) +
      " (observed " +
      qps.to_string() +
      " records/s)",
    )
  }
  if !lossless {
    raise @io.IoError::Invalid("bench-write verification failed")
  }
  if !target_ok {
    raise @io.IoError::Invalid(
      "bench-write below target QPS: " +
      qps.to_string() +
      " < " +
      target_qps.to_string(),
    )
  }
}

///|
/// Guard against an option word landing in a positional slot (6.5 fifth
/// pass, review H1): `backup <dir> --json` used to take "--json" as the
/// output path — the backup silently materialized a directory named
/// `--json` in the process CWD (the long-untracked repo-root artifact is
/// exactly this defect's historical output) while the caller never got the
/// machine-readable output. Commands whose early positional slot is an
/// output path/prefix raise here instead of consuming the option word.
fn reject_option_as_positional(
  cmd : String,
  arg : String,
  slot : String,
) -> Unit raise @io.IoError {
  if arg.has_prefix("--") {
    raise @io.IoError::Invalid(
      "missing <" + slot + "> for " + cmd + ": got " + arg,
    )
  }
}

///|
fn dispatch(args : Array[String]) -> Unit raise @io.IoError {
  if args.length() < 2 {
    println(USAGE)
    return
  }
  let cmd = args[1]
  if cmd == "version" || cmd == "--version" {
    println("moonlog " + MOONLOG_VERSION)
    return
  }
  if args.length() < 3 {
    println(USAGE)
    return
  }
  // RBAC enforcement: once a directory has an RBAC file, every command except
  // `rbac init` (bootstrapping) and `rbac check` (pure diagnosis) requires a
  // MOONLOG_TOKEN role that allows it.
  let bootstrapping = cmd == "rbac" &&
    args.length() > 3 &&
    (args[3] == "init" || args[3] == "check")
  // The HTTP gateway authenticates every request with a Bearer token
  // (6.1/6.2), so launching it must not require the operator to hold a
  // tenant token; otherwise a scoped store could not expose its push endpoint.
  let request_authed_gateway = cmd == "http"
  if !bootstrapping && !request_authed_gateway && !rbac_check(args[2], cmd) {
    record_denied(args[2], cmd, args)
    eprintln(
      "permission denied: '" +
      cmd +
      "' requires MOONLOG_TOKEN with a permitted role",
    )
    // 4.3 error channel: denials must be observable to shell pipelines
    // (M197 left these two RBAC exits at stdout/exit 0; 6.1 third pass).
    @backend_native.exit_process(1)
  }
  // 6.1 index isolation: whole-index operations require an unscoped role.
  if !bootstrapping && global_only_cmd(cmd) && active_scope(args[2]) is Some(_) {
    record_scope_denied(args[2], cmd, b"<whole-index>")
    eprintln(
      "permission denied: '" +
      cmd +
      "' is a whole-index operation and requires an unscoped role",
    )
    @backend_native.exit_process(1)
  }
  // 6.3 operation audit: queries, exports, destructive maintenance and
  // configuration changes leave an attributable allow event (actor + ts +
  // argument summary) before execution, so a failed run still shows who
  // attempted it. Enabled when AUDIT.log or RBAC exists (opt in locally by
  // touching AUDIT.log); `rbac init` always leaves a trail since it
  // bootstraps RBAC itself, `rbac check` stays a pure diagnostic.
  if cmd == "rbac" && args.length() > 3 && args[3] == "init" {
    audit_log(
      args[2],
      audit_actor(args[2]),
      cmd,
      "allow",
      audit_target(cmd, args, 3),
    )
  } else if audit_enabled(args[2]) &&
    audit_cmd_listed(cmd) &&
    !(cmd == "rbac" && args.length() > 3 && args[3] == "check") &&
    cmd != "restore" {
    audit_log(
      args[2],
      audit_actor(args[2]),
      cmd,
      "allow",
      audit_target(cmd, args, 3),
    )
  }
  if cmd == "put" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      let mut ts : String? = (None : String?)
      let mut idempotent = false
      let mut dedup_id : String? = (None : String?)
      let mut partition_str : String? = (None : String?)
      let mut mask = false
      let mut mask_fields : String? = (None : String?)
      let mut meta_str : String? = (None : String?)
      let mut i = 5
      while i < args.length() {
        if args[i] == "--ts" && i + 1 < args.length() {
          ts = Some(args[i + 1])
          i = i + 1
        } else if args[i] == "--idempotent" {
          idempotent = true
        } else if args[i] == "--dedup-id" && i + 1 < args.length() {
          dedup_id = Some(args[i + 1])
          i = i + 1
        } else if args[i] == "--partition" && i + 1 < args.length() {
          partition_str = Some(args[i + 1])
          i = i + 1
        } else if args[i] == "--mask" {
          mask = true
        } else if args[i] == "--mask-fields" && i + 1 < args.length() {
          mask_fields = Some(args[i + 1])
          i = i + 1
        } else if args[i] == "--meta" && i + 1 < args.length() {
          meta_str = Some(args[i + 1])
          i = i + 1
        }
        i = i + 1
      }
      let partition = match partition_str {
        Some(s) => parse_partition(s)
        None => load_partition_policy(args[2])
      }
      let decoration = load_write_decoration(
        args[2],
        mask,
        mask_fields,
        meta_str,
      )
      cmd_put(
        args[2],
        args[3],
        args[4],
        ts,
        idempotent,
        dedup_id,
        partition,
        decoration,
      )
    }
  } else if cmd == "put-if" {
    if args.length() < 6 {
      println(USAGE)
    } else {
      cmd_put_if(args[2], args[3], args[4], args[5])
    }
  } else if cmd == "put-batch" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      let mut batch_id : String? = (None : String?)
      let mut mask = false
      let mut mask_fields : String? = (None : String?)
      let mut meta_str : String? = (None : String?)
      let mut i = 3
      while i < args.length() {
        if args[i] == "--batch-id" && i + 1 < args.length() {
          batch_id = Some(args[i + 1])
          i = i + 2
        } else if args[i] == "--mask" {
          mask = true
          i = i + 1
        } else if args[i] == "--mask-fields" && i + 1 < args.length() {
          mask_fields = Some(args[i + 1])
          i = i + 2
        } else if args[i] == "--meta" && i + 1 < args.length() {
          meta_str = Some(args[i + 1])
          i = i + 2
        } else {
          i = i + 1
        }
      }
      let decoration = load_write_decoration(
        args[2],
        mask,
        mask_fields,
        meta_str,
      )
      cmd_put_batch(args[2], args, batch_id, decoration)
    }
  } else if cmd == "delete" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_delete(args[2], args[3])
    }
  } else if cmd == "get" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_get(args[2], args[3])
    }
  } else if cmd == "scan" {
    let pos_args : Array[String] = []
    let mut since : String? = (None : String?)
    let mut until : String? = (None : String?)
    let mut require_time = false
    let mut timeout : String? = (None : String?)
    let mut i = 3
    while i < args.length() {
      let a = args[i]
      if a == "--since" && i + 1 < args.length() {
        since = Some(args[i + 1])
        i = i + 1
      } else if a == "--until" && i + 1 < args.length() {
        until = Some(args[i + 1])
        i = i + 1
      } else if a == "--require-time" {
        require_time = true
      } else if a == "--timeout" && i + 1 < args.length() {
        timeout = Some(args[i + 1])
        i = i + 1
      } else if a.length() > 0 && a[:1] == "-" {
        raise @io.IoError::Invalid("unknown scan option: " + a)
      } else {
        pos_args.push(a)
      }
      i = i + 1
    }
    if pos_args.length() > 2 {
      raise @io.IoError::Invalid("too many positional arguments for scan")
    }
    let from = if pos_args.length() > 0 { Some(pos_args[0]) } else { None }
    let to = if pos_args.length() > 1 { Some(pos_args[1]) } else { None }
    cmd_scan(args[2], from, to, since, until, require_time, timeout)
  } else if cmd == "scan-prefix" {
    let pos_args : Array[String] = []
    let mut since : String? = (None : String?)
    let mut until : String? = (None : String?)
    let mut require_time = false
    let mut timeout : String? = (None : String?)
    let mut i = 3
    while i < args.length() {
      let a = args[i]
      if a == "--since" && i + 1 < args.length() {
        since = Some(args[i + 1])
        i = i + 1
      } else if a == "--until" && i + 1 < args.length() {
        until = Some(args[i + 1])
        i = i + 1
      } else if a == "--require-time" {
        require_time = true
      } else if a == "--timeout" && i + 1 < args.length() {
        timeout = Some(args[i + 1])
        i = i + 1
      } else if a.length() > 0 && a[:1] == "-" {
        raise @io.IoError::Invalid("unknown scan-prefix option: " + a)
      } else {
        pos_args.push(a)
      }
      i = i + 1
    }
    if pos_args.length() != 1 {
      println(USAGE)
    } else {
      cmd_scan_prefix(args[2], pos_args[0], since, until, require_time, timeout)
    }
  } else if cmd == "scan-range" {
    let pos_args : Array[String] = []
    let mut since : String? = (None : String?)
    let mut until : String? = (None : String?)
    let mut require_time = false
    let mut timeout : String? = (None : String?)
    let mut i = 3
    while i < args.length() {
      let a = args[i]
      if a == "--since" && i + 1 < args.length() {
        since = Some(args[i + 1])
        i = i + 1
      } else if a == "--until" && i + 1 < args.length() {
        until = Some(args[i + 1])
        i = i + 1
      } else if a == "--require-time" {
        require_time = true
      } else if a == "--timeout" && i + 1 < args.length() {
        timeout = Some(args[i + 1])
        i = i + 1
      } else if a.length() > 0 && a[:1] == "-" {
        raise @io.IoError::Invalid("unknown scan-range option: " + a)
      } else {
        pos_args.push(a)
      }
      i = i + 1
    }
    if pos_args.length() < 1 || pos_args.length() > 2 {
      println(USAGE)
    } else {
      let hi = if pos_args.length() > 1 { Some(pos_args[1]) } else { None }
      cmd_scan_range(
        args[2],
        pos_args[0],
        hi,
        since,
        until,
        require_time,
        timeout,
      )
    }
  } else if cmd == "scan-time" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      let mut timeout : String? = (None : String?)
      let mut i = 5
      while i < args.length() {
        let a = args[i]
        if a == "--timeout" && i + 1 < args.length() {
          timeout = Some(args[i + 1])
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown scan-time option: " + a)
        }
        i = i + 1
      }
      cmd_scan_time(args[2], args[3], args[4], timeout)
    }
  } else if cmd == "tail" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut timeout : String? = (None : String?)
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--timeout" && i + 1 < args.length() {
          timeout = Some(args[i + 1])
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown tail option: " + a)
        }
        i = i + 1
      }
      cmd_tail(args[2], args[3], timeout)
    }
  } else if cmd == "recover" {
    cmd_recover(args[2])
  } else if cmd == "stats" {
    let json = args.length() > 3 && args[3] == "json"
    cmd_stats(args[2], json)
  } else if cmd == "partition-policy" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut unit : String? = (None : String?)
      let mut roll_size : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else if a == "--roll-size" && i + 1 < args.length() {
          roll_size = Some(args[i + 1])
          i = i + 1
        } else if a == "day" || a == "hour" || a == "off" {
          unit = Some(a)
        } else {
          raise @io.IoError::Invalid("unknown partition-policy argument: " + a)
        }
        i = i + 1
      }
      cmd_partition_policy(args[2], unit, roll_size, json)
    }
  } else if cmd == "schema-policy" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut mode : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else {
          mode = Some(a)
        }
        i = i + 1
      }
      cmd_schema_policy(args[2], mode, json)
    }
  } else if cmd == "mask-policy" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut mode : String? = (None : String?)
      let mut fields : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else if a == "--fields" && i + 1 < args.length() {
          fields = Some(args[i + 1])
          i = i + 1
        } else {
          mode = Some(a)
        }
        i = i + 1
      }
      cmd_mask_policy(args[2], mode, fields, json)
    }
  } else if cmd == "meta-policy" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut content : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else {
          content = Some(a)
        }
        i = i + 1
      }
      cmd_meta_policy(args[2], content, json)
    }
  } else if cmd == "tier-policy" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut cold_dir : String? = (None : String?)
      let mut warm : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else if a == "--cold-dir" && i + 1 < args.length() {
          cold_dir = Some(args[i + 1])
          i = i + 1
        } else if a == "--warm" && i + 1 < args.length() {
          warm = Some(args[i + 1])
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown tier-policy argument: " + a)
        }
        i = i + 1
      }
      cmd_tier_policy(args[2], cold_dir, warm, json)
    }
  } else if cmd == "partitions" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      // The default view unit follows the directory's PARTITION policy: an
      // hour-partitioned store viewed per day aggregates three buckets into
      // one line, which reads as "no new partitions were rolled" — the exact
      // thing 3.1's auto-roll view must make visible. An explicit --unit
      // still wins.
      let pol_ms = load_partition_policy(args[2])
      let mut unit = if pol_ms == 3600000L { "hour" } else { "day" }
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--unit" && i + 1 < args.length() {
          unit = args[i + 1]
          i = i + 1
        } else if a == "--json" {
          json = true
        }
        i = i + 1
      }
      cmd_partitions(args[2], unit, json)
    }
  } else if cmd == "fsck" {
    let mut fast = false
    let mut fix = false
    let mut dry = false
    let mut i = 3
    while i < args.length() {
      if args[i] == "fast" {
        fast = true
      } else if args[i] == "--fix" {
        fix = true
      } else if args[i] == "--dry-run" {
        fix = true
        dry = true
      }
      i = i + 1
    }
    cmd_fsck(args[2], fast, fix, dry)
  } else if cmd == "backup" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "dst")
      let mut json = false
      for j in 4..<args.length() {
        if args[j] == "--json" {
          json = true
        } else {
          raise @io.IoError::Invalid("unknown backup option: " + args[j])
        }
      }
      cmd_backup(args[2], args[3], json)
    }
  } else if cmd == "restore" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "dst")
      let mut json = false
      for j in 4..<args.length() {
        if args[j] == "--json" {
          json = true
        } else {
          raise @io.IoError::Invalid("unknown restore option: " + args[j])
        }
      }
      cmd_restore(args[2], args[3], json)
    }
  } else if cmd == "follow" {
    let mut start = "0"
    let mut once = false
    let mut commit = false
    let mut json = false
    let mut name : String? = (None : String?)
    let mut match_text : String? = (None : String?)
    let mut level_min : String? = (None : String?)
    let mut service : String? = (None : String?)
    let mut flush = false
    let mut no_flush = false
    let mut i = 3
    while i < args.length() {
      let a = args[i]
      if a == "--once" {
        once = true
      } else if a == "--commit" {
        commit = true
      } else if a == "--json" {
        json = true
      } else if a == "--name" && i + 1 < args.length() {
        name = Some(args[i + 1])
        i = i + 1
      } else if a == "--match" && i + 1 < args.length() {
        match_text = Some(args[i + 1])
        i = i + 1
      } else if a == "--level-min" && i + 1 < args.length() {
        level_min = Some(args[i + 1])
        i = i + 1
      } else if a == "--service" && i + 1 < args.length() {
        service = Some(args[i + 1])
        i = i + 1
      } else if a == "--flush" {
        flush = true
      } else if a == "--no-flush" {
        no_flush = true
      } else if a.length() >= 2 && a[0].to_int() == 45 && a[1].to_int() == 45 {
        raise @io.IoError::Invalid("unknown follow option: " + a)
      } else {
        start = a
      }
      i = i + 1
    }
    cmd_follow(
      args[2],
      start,
      once,
      commit,
      json,
      name,
      match_text,
      level_min,
      service,
      flush,
      no_flush,
    )
  } else if cmd == "ingest" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut follow = false
      let mut fifo = false
      let mut format = "lines"
      let mut key = "log"
      let mut key_field = "key"
      let mut key_field_explicit = false
      let mut value_field = ""
      let mut ts_field : String? = (None : String?)
      let mut template : String? = (None : String?)
      let mut idempotent = false
      let mut dedup_field : String? = (None : String?)
      let mut schema = false
      let mut no_schema = false
      let mut clock_skew : String? = (None : String?)
      let mut clock_skew_field : String? = (None : String?)
      let mut mask = false
      let mut mask_fields : String? = (None : String?)
      let mut meta_str : String? = (None : String?)
      let mut partition_str : String? = (None : String?)
      let mut from_str : String? = (None : String?)
      let mut batch : String? = (None : String?)
      let mut interval : String? = (None : String?)
      let mut min_level : String? = (None : String?)
      let mut level_field : String? = (None : String?)
      let mut sample_rate : String? = (None : String?)
      let mut cursor_name_opt : String? = (None : String?)
      let mut include_str : String? = (None : String?)
      let mut exclude_str : String? = (None : String?)
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--follow" {
          follow = true
        } else if a == "--fifo" {
          fifo = true
        } else if a == "--once" {
          follow = false
        } else if a == "--format" && i + 1 < args.length() {
          format = args[i + 1]
          i = i + 1
        } else if a == "--key" && i + 1 < args.length() {
          key = args[i + 1]
          i = i + 1
        } else if a == "--key-field" && i + 1 < args.length() {
          key_field = args[i + 1]
          key_field_explicit = true
          i = i + 1
        } else if a == "--value-field" && i + 1 < args.length() {
          value_field = args[i + 1]
          i = i + 1
        } else if a == "--from" && i + 1 < args.length() {
          from_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--batch" && i + 1 < args.length() {
          batch = Some(args[i + 1])
          i = i + 1
        } else if a == "--interval" && i + 1 < args.length() {
          interval = Some(args[i + 1])
          i = i + 1
        } else if a == "--ts-field" && i + 1 < args.length() {
          ts_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--template" && i + 1 < args.length() {
          template = Some(args[i + 1])
          i = i + 1
        } else if a == "--idempotent" {
          idempotent = true
        } else if a == "--dedup-field" && i + 1 < args.length() {
          dedup_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--min-level" && i + 1 < args.length() {
          min_level = Some(args[i + 1])
          i = i + 1
        } else if a == "--level-field" && i + 1 < args.length() {
          level_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--sample-rate" && i + 1 < args.length() {
          sample_rate = Some(args[i + 1])
          i = i + 1
        } else if a == "--cursor-name" && i + 1 < args.length() {
          cursor_name_opt = Some(args[i + 1])
          i = i + 1
        } else if a == "--include" && i + 1 < args.length() {
          include_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--exclude" && i + 1 < args.length() {
          exclude_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--schema" {
          schema = true
        } else if a == "--no-schema" {
          no_schema = true
        } else if a == "--clock-skew" && i + 1 < args.length() {
          clock_skew = Some(args[i + 1])
          i = i + 1
        } else if a == "--mask" {
          mask = true
        } else if a == "--meta" && i + 1 < args.length() {
          meta_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--partition" && i + 1 < args.length() {
          partition_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--clock-skew-field" && i + 1 < args.length() {
          clock_skew_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--mask-fields" && i + 1 < args.length() {
          mask_fields = Some(args[i + 1])
          i = i + 1
        } else if a.length() >= 2 && a[0].to_int() == 45 && a[1].to_int() == 45 {
          raise @io.IoError::Invalid("unknown ingest option: " + a)
        } else {
          raise @io.IoError::Invalid("unexpected ingest argument: " + a)
        }
        i = i + 1
      }
      let sampling = parse_sampling_config(
        min_level, level_field, sample_rate, include_str, exclude_str,
      )
      let batch_n = match batch {
        Some(s) =>
          @string.parse_int(s) catch {
            _ => raise @io.IoError::Invalid("invalid batch: " + s)
          }
        None => 256
      }
      let from_bytes : Int64? = match from_str {
        Some(s) =>
          Some(
            @string.parse_int64(s) catch {
              _ => raise @io.IoError::Invalid("invalid offset: " + s)
            },
          )
        None => None
      }
      let skew_ms : Int64 = match clock_skew {
        Some(s) => parse_skew_ms(s)
        None => 0
      }
      // 2.4 fourth round: the directory MASK/META policies turn masking and
      // enrichment on for this run even when the agent forgets the flags;
      // an explicit --meta overrides the policy (SCHEMA parity), and custom
      // --mask-fields merge with the policy's field list.
      let (pol_mask_on, pol_mask_fields) = load_mask_policy(args[2])
      let mask_on = mask || pol_mask_on
      let mask_fields_final = match mask_fields {
        Some(s) => {
          let merged = csv_to_bytes_list(s)
          for b in pol_mask_fields {
            merged.push(b)
          }
          merged
        }
        None => pol_mask_fields
      }
      let meta_final = match meta_str {
        Some(s) => Some(parse_meta_pairs(s))
        None => load_meta_policy(args[2])
      }
      let opts : IngestOptions = {
        format,
        key_bytes: @utf8.encode(key),
        field_bytes: @utf8.encode(key_field),
        key_field_explicit,
        value_field_bytes: @utf8.encode(value_field),
        ts_field_bytes: match ts_field {
          Some(f) => Some(@utf8.encode(f))
          None => None
        },
        template_bytes: match template {
          Some(t) => Some(@utf8.encode(t))
          None => None
        },
        batch_n,
        idempotent,
        dedup_field_bytes: match dedup_field {
          Some(s) => Some(@utf8.encode(s))
          None => None
        },
        sampling,
        from_bytes,
        // Explicit --schema wins, --no-schema opts out, and the persisted
        // `SCHEMA` policy (schema-policy on) enables normalization by default
        // for every write path.
        schema: !no_schema && (schema || load_schema_policy(args[2])),
        clock_skew_ms: skew_ms,
        clock_skew_field_bytes: match clock_skew_field {
          Some(s) => Some(@utf8.encode(s))
          None => None
        },
        mask: mask_on,
        mask_extra: mask_fields_final,
        meta_bytes: meta_final,
        partition_ms: match partition_str {
          Some(s) => parse_partition(s)
          None => load_partition_policy(args[2])
        },
        skip_quota: false,
        skip_scope: false,
        sync: batch_entry_sync(),
      }
      cmd_ingest(
        args[2],
        args[3],
        follow,
        fifo,
        opts,
        interval,
        cursor_name_opt,
      )
    }
  } else if cmd == "http" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut port : String? = (None : String?)
      let mut queue_cap : String? = (None : String?)
      let mut queue_bytes : String? = (None : String?)
      let mut batch : String? = (None : String?)
      let mut backlog_alert : String? = (None : String?)
      let mut format = "lines"
      let mut key = "log"
      let mut key_field = "key"
      let mut key_field_explicit = false
      let mut value_field = ""
      let mut ts_field : String? = (None : String?)
      let mut template : String? = (None : String?)
      let mut idempotent = false
      let mut dedup_field : String? = (None : String?)
      let mut schema = false
      let mut no_schema = false
      let mut clock_skew : String? = (None : String?)
      let mut clock_skew_field : String? = (None : String?)
      let mut mask = false
      let mut mask_fields : String? = (None : String?)
      let mut meta_str : String? = (None : String?)
      let mut partition_str : String? = (None : String?)
      let mut min_level : String? = (None : String?)
      let mut level_field : String? = (None : String?)
      let mut sample_rate : String? = (None : String?)
      let mut include_str : String? = (None : String?)
      let mut exclude_str : String? = (None : String?)
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--port" && i + 1 < args.length() {
          port = Some(args[i + 1])
          i = i + 1
        } else if a == "--queue" && i + 1 < args.length() {
          queue_cap = Some(args[i + 1])
          i = i + 1
        } else if a == "--queue-bytes" && i + 1 < args.length() {
          queue_bytes = Some(args[i + 1])
          i = i + 1
        } else if a == "--batch" && i + 1 < args.length() {
          batch = Some(args[i + 1])
          i = i + 1
        } else if a == "--backlog-alert" && i + 1 < args.length() {
          backlog_alert = Some(args[i + 1])
          i = i + 1
        } else if a == "--format" && i + 1 < args.length() {
          format = args[i + 1]
          i = i + 1
        } else if a == "--key" && i + 1 < args.length() {
          key = args[i + 1]
          i = i + 1
        } else if a == "--key-field" && i + 1 < args.length() {
          key_field = args[i + 1]
          key_field_explicit = true
          i = i + 1
        } else if a == "--value-field" && i + 1 < args.length() {
          value_field = args[i + 1]
          i = i + 1
        } else if a == "--ts-field" && i + 1 < args.length() {
          ts_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--template" && i + 1 < args.length() {
          template = Some(args[i + 1])
          i = i + 1
        } else if a == "--idempotent" {
          idempotent = true
        } else if a == "--dedup-field" && i + 1 < args.length() {
          dedup_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--min-level" && i + 1 < args.length() {
          min_level = Some(args[i + 1])
          i = i + 1
        } else if a == "--level-field" && i + 1 < args.length() {
          level_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--sample-rate" && i + 1 < args.length() {
          sample_rate = Some(args[i + 1])
          i = i + 1
        } else if a == "--include" && i + 1 < args.length() {
          include_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--exclude" && i + 1 < args.length() {
          exclude_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--schema" {
          schema = true
        } else if a == "--no-schema" {
          no_schema = true
        } else if a == "--clock-skew" && i + 1 < args.length() {
          clock_skew = Some(args[i + 1])
          i = i + 1
        } else if a == "--mask" {
          mask = true
        } else if a == "--meta" && i + 1 < args.length() {
          meta_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--partition" && i + 1 < args.length() {
          partition_str = Some(args[i + 1])
          i = i + 1
        } else if a == "--clock-skew-field" && i + 1 < args.length() {
          clock_skew_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--mask-fields" && i + 1 < args.length() {
          mask_fields = Some(args[i + 1])
          i = i + 1
        } else if a.length() >= 2 && a[0].to_int() == 45 && a[1].to_int() == 45 {
          raise @io.IoError::Invalid("unknown http option: " + a)
        } else {
          raise @io.IoError::Invalid("unexpected http argument: " + a)
        }
        i = i + 1
      }
      let sampling = parse_sampling_config(
        min_level, level_field, sample_rate, include_str, exclude_str,
      )
      let batch_n = match batch {
        Some(s) =>
          @string.parse_int(s) catch {
            _ => raise @io.IoError::Invalid("invalid batch: " + s)
          }
        None => 256
      }
      let skew_ms : Int64 = match clock_skew {
        Some(s) => parse_skew_ms(s)
        None => 0
      }
      // 2.4 fourth round: the directory MASK/META policies turn masking and
      // enrichment on for this run even when the agent forgets the flags;
      // an explicit --meta overrides the policy (SCHEMA parity), and custom
      // --mask-fields merge with the policy's field list.
      let (pol_mask_on, pol_mask_fields) = load_mask_policy(args[2])
      let mask_on = mask || pol_mask_on
      let mask_fields_final = match mask_fields {
        Some(s) => {
          let merged = csv_to_bytes_list(s)
          for b in pol_mask_fields {
            merged.push(b)
          }
          merged
        }
        None => pol_mask_fields
      }
      let meta_final = match meta_str {
        Some(s) => Some(parse_meta_pairs(s))
        None => load_meta_policy(args[2])
      }
      let opts : IngestOptions = {
        format,
        key_bytes: @utf8.encode(key),
        field_bytes: @utf8.encode(key_field),
        key_field_explicit,
        value_field_bytes: @utf8.encode(value_field),
        ts_field_bytes: match ts_field {
          Some(f) => Some(@utf8.encode(f))
          None => None
        },
        template_bytes: match template {
          Some(t) => Some(@utf8.encode(t))
          None => None
        },
        batch_n,
        idempotent,
        dedup_field_bytes: match dedup_field {
          Some(s) => Some(@utf8.encode(s))
          None => None
        },
        sampling,
        from_bytes: None,
        // Same policy merge as ingest: explicit flag, --no-schema opt-out,
        // directory `SCHEMA` policy as the default.
        schema: !no_schema && (schema || load_schema_policy(args[2])),
        clock_skew_ms: skew_ms,
        clock_skew_field_bytes: match clock_skew_field {
          Some(s) => Some(@utf8.encode(s))
          None => None
        },
        mask: mask_on,
        mask_extra: mask_fields_final,
        meta_bytes: meta_final,
        partition_ms: match partition_str {
          Some(s) => parse_partition(s)
          None => load_partition_policy(args[2])
        },
        // 6.2: the HTTP server accounts per-tenant write quota on accept.
        skip_quota: true,
        // 1.3: admission already enforced the Bearer role's scope per key; the
        // drain must not re-check it against the process env token.
        skip_scope: true,
        sync: @log.SyncPolicy::Batch,
      }
      cmd_http(
        args[2],
        port,
        queue_cap,
        queue_bytes,
        batch,
        backlog_alert,
        opts,
      )
    }
  } else if cmd == "parse-check" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut format = "json"
      let mut template : String? = (None : String?)
      let mut sample_n = 5
      let mut as_json = false
      let mut schema = false
      // Expected field values (`--expect name=value`, or `name` for a
      // non-empty check): turns "extraction accuracy" from a field-count into
      // a per-value verdict, so a template that splits a line at the wrong
      // place stops reporting 100%.
      let expects : Array[String] = []
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--format" && i + 1 < args.length() {
          format = args[i + 1]
          i = i + 1
        } else if a == "--template" && i + 1 < args.length() {
          template = Some(args[i + 1])
          i = i + 1
        } else if a == "--sample" && i + 1 < args.length() {
          sample_n = @string.parse_int(args[i + 1]) catch {
            _ => raise @io.IoError::Invalid("invalid sample: " + args[i + 1])
          }
          i = i + 1
        } else if a == "--json" {
          as_json = true
        } else if a == "--schema" {
          schema = true
        } else if a == "--expect" && i + 1 < args.length() {
          expects.push(args[i + 1])
          i = i + 1
        }
        i = i + 1
      }
      cmd_parse_check(
        args[2],
        format,
        template,
        sample_n,
        as_json,
        schema,
        expects,
      )
    }
  } else if cmd == "bench-write" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut batch : String? = (None : String?)
      let mut sync : String? = (None : String?)
      let mut warmup : String? = (None : String?)
      let mut target_qps : String? = (None : String?)
      let mut prefix = "bench:"
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--batch" && i + 1 < args.length() {
          batch = Some(args[i + 1])
          i = i + 1
        } else if a == "--sync" && i + 1 < args.length() {
          sync = Some(args[i + 1])
          i = i + 1
        } else if a == "--warmup" && i + 1 < args.length() {
          warmup = Some(args[i + 1])
          i = i + 1
        } else if a == "--target-qps" && i + 1 < args.length() {
          target_qps = Some(args[i + 1])
          i = i + 1
        } else if a == "--prefix" && i + 1 < args.length() {
          prefix = args[i + 1]
          i = i + 1
        } else if a.has_prefix("--") {
          raise @io.IoError::Invalid("unknown bench-write option: " + a)
        }
        i = i + 1
      }
      cmd_bench_write(args[2], args[3], batch, sync, warmup, prefix, target_qps)
    }
  } else if cmd == "search" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut field = "both"
      let mut ignore_case = false
      let mut inverted = false
      let mut wildcard = false
      let mut limit : String? = (None : String?)
      let mut from : String? = (None : String?)
      let mut to : String? = (None : String?)
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut require_time = false
      let mut timeout : String? = (None : String?)
      let mut json = false
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--ignore-case" {
          ignore_case = true
        } else if a == "--inverted" {
          inverted = true
        } else if a == "--wildcard" {
          wildcard = true
        } else if a == "--field" && i + 1 < args.length() {
          field = args[i + 1]
          i = i + 1
        } else if a == "--limit" && i + 1 < args.length() {
          limit = Some(args[i + 1])
          i = i + 1
        } else if a == "--from" && i + 1 < args.length() {
          from = Some(args[i + 1])
          i = i + 1
        } else if a == "--to" && i + 1 < args.length() {
          to = Some(args[i + 1])
          i = i + 1
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--require-time" {
          require_time = true
        } else if a == "--timeout" && i + 1 < args.length() {
          timeout = Some(args[i + 1])
          i = i + 1
        } else if a == "--json" {
          json = true
        } else {
          raise @io.IoError::Invalid("unknown search option: " + a)
        }
        i = i + 1
      }
      cmd_search(
        args[2],
        args[3],
        field,
        ignore_case,
        limit,
        from,
        to,
        inverted,
        wildcard,
        since,
        until,
        require_time,
        timeout,
        json,
      )
    }
  } else if cmd == "query" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut level : String? = (None : String?)
      let mut service : String? = (None : String?)
      let mut host : String? = (None : String?)
      let mut trace_id : String? = (None : String?)
      let mut level_min : String? = (None : String?)
      let mut level_max : String? = (None : String?)
      let mut contains : String? = (None : String?)
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut limit : String? = (None : String?)
      let mut indexed = false
      let mut sort_by_time = false
      let mut field_filter : (String, String)? = (None : (String, String)?)
      let mut json = false
      let mut require_time = false
      let mut timeout : String? = (None : String?)
      let mut explain = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--level" && i + 1 < args.length() {
          level = Some(args[i + 1])
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else if a == "--host" && i + 1 < args.length() {
          host = Some(args[i + 1])
          i = i + 1
        } else if a == "--trace-id" && i + 1 < args.length() {
          trace_id = Some(args[i + 1])
          i = i + 1
        } else if a == "--level-min" && i + 1 < args.length() {
          level_min = Some(args[i + 1])
          i = i + 1
        } else if a == "--level-max" && i + 1 < args.length() {
          level_max = Some(args[i + 1])
          i = i + 1
        } else if a == "--contains" && i + 1 < args.length() {
          contains = Some(args[i + 1])
          i = i + 1
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--limit" && i + 1 < args.length() {
          limit = Some(args[i + 1])
          i = i + 1
        } else if a == "--indexed" {
          indexed = true
        } else if a == "--sort-by-time" {
          sort_by_time = true
        } else if a == "--require-time" {
          require_time = true
        } else if a == "--timeout" && i + 1 < args.length() {
          timeout = Some(args[i + 1])
          i = i + 1
        } else if a == "--json" {
          json = true
        } else if a == "--explain" {
          explain = true
        } else if a == "--where" && i + 1 < args.length() {
          let spec = args[i + 1]
          let eq = spec.find("=")
          match eq {
            Some(e) =>
              if e == 0 {
                raise @io.IoError::Invalid("invalid --where: " + spec)
              } else {
                field_filter = Some(
                  (spec[0:e].to_owned(), spec[e + 1:spec.length()].to_owned()),
                )
              }
            None =>
              raise @io.IoError::Invalid(
                "invalid --where: " + spec + " (name=value)",
              )
          }
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown query argument: " + a)
        }
        i = i + 1
      }
      cmd_query(
        args[2],
        level,
        service,
        host,
        trace_id,
        level_min,
        level_max,
        contains,
        since,
        until,
        limit,
        indexed,
        sort_by_time,
        field_filter,
        json,
        require_time,
        timeout,
        explain,
      )
    }
  } else if cmd == "context" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut before : String? = (None : String?)
      let mut after : String? = (None : String?)
      let mut trace_id : String? = (None : String?)
      let mut service : String? = (None : String?)
      let mut thread_id : String? = (None : String?)
      let mut sort_by_time = false
      let mut json = false
      let mut timeout : String? = (None : String?)
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--before" && i + 1 < args.length() {
          before = Some(args[i + 1])
          i = i + 1
        } else if a == "--after" && i + 1 < args.length() {
          after = Some(args[i + 1])
          i = i + 1
        } else if a == "--trace-id" && i + 1 < args.length() {
          trace_id = Some(args[i + 1])
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else if a == "--thread-id" && i + 1 < args.length() {
          thread_id = Some(args[i + 1])
          i = i + 1
        } else if a == "--sort-by-time" {
          sort_by_time = true
        } else if a == "--json" {
          json = true
        } else if a == "--timeout" && i + 1 < args.length() {
          timeout = Some(args[i + 1])
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown context option: " + a)
        }
        i = i + 1
      }
      cmd_context(
        args[2],
        args[3],
        before,
        after,
        trace_id,
        service,
        thread_id,
        sort_by_time,
        json,
        timeout,
      )
    }
  } else if cmd == "aggregate" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut by = "key"
      let mut kv_field : String? = (None : String?)
      let mut match_text : String? = (None : String?)
      let mut top : String? = (None : String?)
      let mut quantile : String? = (None : String?)
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut json = false
      let mut require_time = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else if a == "--require-time" {
          require_time = true
        } else if a == "--by" && i + 1 < args.length() {
          by = args[i + 1]
          i = i + 1
        } else if a == "--kv-field" && i + 1 < args.length() {
          kv_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--quantile" && i + 1 < args.length() {
          quantile = Some(args[i + 1])
          i = i + 1
        } else if a == "--match" && i + 1 < args.length() {
          match_text = Some(args[i + 1])
          i = i + 1
        } else if a == "--top" && i + 1 < args.length() {
          top = Some(args[i + 1])
          i = i + 1
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a.length() >= 2 && a[0].to_int() == 45 && a[1].to_int() == 45 {
          raise @io.IoError::Invalid("unknown aggregate option: " + a)
        } else {
          raise @io.IoError::Invalid("unexpected aggregate argument: " + a)
        }
        i = i + 1
      }
      cmd_aggregate(
        args[2],
        by,
        kv_field,
        match_text,
        top,
        json,
        quantile,
        since,
        until,
        require_time,
      )
    }
  } else if cmd == "cluster" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut match_text : String? = (None : String?)
      let mut top : String? = (None : String?)
      let mut stacks = false
      let mut json = false
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut min_count : String? = (None : String?)
      let mut require_time = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--match" && i + 1 < args.length() {
          match_text = Some(args[i + 1])
          i = i + 1
        } else if a == "--top" && i + 1 < args.length() {
          top = Some(args[i + 1])
          i = i + 1
        } else if a == "--stacks" {
          stacks = true
        } else if a == "--json" {
          json = true
        } else if a == "--require-time" {
          require_time = true
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--min-count" && i + 1 < args.length() {
          min_count = Some(args[i + 1])
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown cluster option: " + a)
        }
        i = i + 1
      }
      cmd_cluster(
        args[2],
        match_text,
        top,
        stacks,
        json,
        since,
        until,
        min_count,
        require_time,
      )
    }
  } else if cmd == "trend" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut bucket = "hour"
      let mut match_text : String? = (None : String?)
      let mut width : String? = (None : String?)
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut json = false
      let mut level_min : String? = (None : String?)
      let mut service : String? = (None : String?)
      let mut require_time = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--bucket" && i + 1 < args.length() {
          bucket = args[i + 1]
          i = i + 1
        } else if a == "--unit" && i + 1 < args.length() {
          // The README documented `--unit` but only `--bucket` was wired;
          // `trend --unit minute` failed with "unknown trend option". Accept
          // both spellings, `--bucket` kept for existing scripts.
          bucket = args[i + 1]
          i = i + 1
        } else if a == "--match" && i + 1 < args.length() {
          match_text = Some(args[i + 1])
          i = i + 1
        } else if a == "--width" && i + 1 < args.length() {
          width = Some(args[i + 1])
          i = i + 1
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--json" {
          json = true
        } else if a == "--require-time" {
          require_time = true
        } else if a == "--level-min" && i + 1 < args.length() {
          level_min = Some(args[i + 1])
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else {
          raise @io.IoError::Invalid("unknown trend option: " + a)
        }
        i = i + 1
      }
      cmd_trend(
        args[2],
        bucket,
        match_text,
        width,
        since,
        until,
        json,
        level_min,
        service,
        require_time,
      )
    }
  } else if cmd == "dashboard" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut last_sec = "3600"
      let mut bucket = "minute"
      let mut quantile_field : String? = (None : String?)
      let mut service : String? = (None : String?)
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut by = "service"
      let mut top = "5"
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--last" && i + 1 < args.length() {
          last_sec = args[i + 1]
          i = i + 1
        } else if a == "--bucket" && i + 1 < args.length() {
          bucket = args[i + 1]
          i = i + 1
        } else if a == "--quantile-field" && i + 1 < args.length() {
          quantile_field = Some(args[i + 1])
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--by" && i + 1 < args.length() {
          by = args[i + 1]
          i = i + 1
        } else if a == "--top" && i + 1 < args.length() {
          top = args[i + 1]
          i = i + 1
        } else if a == "--json" {
          json = true
        } else {
          raise @io.IoError::Invalid("unknown dashboard option: " + a)
        }
        i = i + 1
      }
      cmd_dashboard(
        args[2],
        last_sec,
        bucket,
        quantile_field,
        service,
        since,
        until,
        by,
        top,
        json,
      )
    }
  } else if cmd == "anomalies" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut baseline_sec = "604800"
      let mut recent_sec = "3600"
      let mut sigma = "3"
      let mut min_count = "2"
      let mut top = "10"
      let mut service : String? = (None : String?)
      let mut spike_factor_s : String? = (None : String?)
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--baseline" && i + 1 < args.length() {
          baseline_sec = args[i + 1]
          i = i + 1
        } else if a == "--recent" && i + 1 < args.length() {
          recent_sec = args[i + 1]
          i = i + 1
        } else if a == "--sigma" && i + 1 < args.length() {
          sigma = args[i + 1]
          i = i + 1
        } else if a == "--min-count" && i + 1 < args.length() {
          min_count = args[i + 1]
          i = i + 1
        } else if a == "--top" && i + 1 < args.length() {
          top = args[i + 1]
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else if a == "--spike-factor" && i + 1 < args.length() {
          spike_factor_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--json" {
          json = true
        } else {
          raise @io.IoError::Invalid("unknown anomalies option: " + a)
        }
        i = i + 1
      }
      cmd_anomalies(
        args[2],
        baseline_sec,
        recent_sec,
        sigma,
        min_count,
        top,
        service,
        spike_factor_s,
        since,
        until,
        json,
      )
    }
  } else if cmd == "audit" {
    let mut actor_f : String? = (None : String?)
    let mut action_f : String? = (None : String?)
    let mut decision_f : String? = (None : String?)
    let mut since : String? = (None : String?)
    let mut until : String? = (None : String?)
    let mut limit : String? = (None : String?)
    let mut keep : String? = (None : String?)
    let mut json = false
    let mut all = false
    let mut verify = false
    let mut rotate = false
    let mut i = 3
    while i < args.length() {
      let a = args[i]
      if a == "--actor" && i + 1 < args.length() {
        actor_f = Some(args[i + 1])
        i = i + 1
      } else if a == "--action" && i + 1 < args.length() {
        action_f = Some(args[i + 1])
        i = i + 1
      } else if a == "--decision" && i + 1 < args.length() {
        decision_f = Some(args[i + 1])
        i = i + 1
      } else if a == "--since" && i + 1 < args.length() {
        since = Some(args[i + 1])
        i = i + 1
      } else if a == "--until" && i + 1 < args.length() {
        until = Some(args[i + 1])
        i = i + 1
      } else if a == "--limit" && i + 1 < args.length() {
        limit = Some(args[i + 1])
        i = i + 1
      } else if a == "--keep" && i + 1 < args.length() {
        keep = Some(args[i + 1])
        i = i + 1
      } else if a == "--json" {
        json = true
      } else if a == "--all" {
        all = true
      } else if a == "--verify" {
        verify = true
      } else if a == "--rotate" {
        rotate = true
      } else {
        raise @io.IoError::Invalid("unknown audit option: " + a)
      }
      i = i + 1
    }
    cmd_audit(
      args[2],
      actor_f,
      action_f,
      decision_f,
      since,
      until,
      limit,
      json,
      all,
      verify,
      rotate,
      keep,
    )
  } else if cmd == "alert" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut threshold : String? = (None : String?)
      let mut window = "hour"
      let mut notify_file : String? = (None : String?)
      let mut webhook : String? = (None : String?)
      let mut json = false
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else if a == "--threshold" && i + 1 < args.length() {
          threshold = Some(args[i + 1])
          i = i + 1
        } else if a == "--window" && i + 1 < args.length() {
          window = args[i + 1]
          i = i + 1
        } else if a == "--notify-file" && i + 1 < args.length() {
          notify_file = Some(args[i + 1])
          i = i + 1
        } else if a == "--webhook" && i + 1 < args.length() {
          webhook = Some(args[i + 1])
          i = i + 1
        }
        i = i + 1
      }
      match threshold {
        Some(t) =>
          cmd_alert(args[2], args[3], t, window, notify_file, webhook, json)
        None => raise @io.IoError::Invalid("alert requires --threshold")
      }
    }
  } else if cmd == "watch" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut threshold : String? = (None : String?)
      let mut window_sec : String? = (None : String?)
      let mut metric : String? = (None : String?)
      let mut metric_threshold : String? = (None : String?)
      let mut level_min : String? = (None : String?)
      let mut service : String? = (None : String?)
      let mut every_ms : String? = (None : String?)
      let mut notify_file : String? = (None : String?)
      let mut webhook : String? = (None : String?)
      let mut dingtalk : String? = (None : String?)
      let mut wecom : String? = (None : String?)
      let mut email_to : String? = (None : String?)
      let mut smtp_url : String? = (None : String?)
      let mut escalate_sec : String? = (None : String?)
      let mut min_samples_s : String? = (None : String?)
      let mut resolve_after_s : String? = (None : String?)
      let mut snooze_until_s : String? = (None : String?)
      let mut realert_sec_s : String? = (None : String?)
      let mut metric_stat_s : String? = (None : String?)
      let mut buffer_max_s : String? = (None : String?)
      let mut notify_dry = false
      let mut json = false
      let mut once = false
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--threshold" && i + 1 < args.length() {
          threshold = Some(args[i + 1])
          i = i + 1
        } else if a == "--window-sec" && i + 1 < args.length() {
          window_sec = Some(args[i + 1])
          i = i + 1
        } else if a == "--metric" && i + 1 < args.length() {
          metric = Some(args[i + 1])
          i = i + 1
        } else if a == "--metric-threshold" && i + 1 < args.length() {
          metric_threshold = Some(args[i + 1])
          i = i + 1
        } else if a == "--level-min" && i + 1 < args.length() {
          level_min = Some(args[i + 1])
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else if a == "--every" && i + 1 < args.length() {
          every_ms = Some(args[i + 1])
          i = i + 1
        } else if a == "--notify-file" && i + 1 < args.length() {
          notify_file = Some(args[i + 1])
          i = i + 1
        } else if a == "--webhook" && i + 1 < args.length() {
          webhook = Some(args[i + 1])
          i = i + 1
        } else if a == "--dingtalk" && i + 1 < args.length() {
          dingtalk = Some(args[i + 1])
          i = i + 1
        } else if a == "--wecom" && i + 1 < args.length() {
          wecom = Some(args[i + 1])
          i = i + 1
        } else if a == "--email" && i + 1 < args.length() {
          email_to = Some(args[i + 1])
          i = i + 1
        } else if a == "--smtp-url" && i + 1 < args.length() {
          smtp_url = Some(args[i + 1])
          i = i + 1
        } else if a == "--escalate-sec" && i + 1 < args.length() {
          escalate_sec = Some(args[i + 1])
          i = i + 1
        } else if a == "--min-samples" && i + 1 < args.length() {
          min_samples_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--resolve-after" && i + 1 < args.length() {
          resolve_after_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--snooze-until" && i + 1 < args.length() {
          snooze_until_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--re-alert-sec" && i + 1 < args.length() {
          realert_sec_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--metric-stat" && i + 1 < args.length() {
          metric_stat_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--buffer-max" && i + 1 < args.length() {
          buffer_max_s = Some(args[i + 1])
          i = i + 1
        } else if a == "--notify-dry-run" {
          notify_dry = true
        } else if a == "--json" {
          json = true
        } else if a == "--once" {
          once = true
        } else {
          raise @io.IoError::Invalid("unknown watch option: " + a)
        }
        i = i + 1
      }
      match threshold {
        Some(t) =>
          cmd_watch(
            args[2],
            args[3],
            t,
            match window_sec {
              Some(w) => w
              None => "5"
            },
            metric,
            metric_threshold,
            metric_stat_s,
            buffer_max_s,
            level_min,
            service,
            every_ms,
            notify_file,
            webhook,
            dingtalk,
            wecom,
            email_to,
            smtp_url,
            escalate_sec,
            notify_dry,
            json,
            once,
            min_samples_s,
            resolve_after_s,
            snooze_until_s,
            realert_sec_s,
          )
        None => raise @io.IoError::Invalid("watch requires --threshold")
      }
    }
  } else if cmd == "baseline" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut match_text : String? = (None : String?)
      let mut window = "hour"
      let mut sigma : String? = (None : String?)
      let mut min_windows : String? = (None : String?)
      let mut notify_file : String? = (None : String?)
      let mut webhook : String? = (None : String?)
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--match" && i + 1 < args.length() {
          match_text = Some(args[i + 1])
          i = i + 1
        } else if a == "--window" && i + 1 < args.length() {
          window = args[i + 1]
          i = i + 1
        } else if a == "--sigma" && i + 1 < args.length() {
          sigma = Some(args[i + 1])
          i = i + 1
        } else if a == "--min-windows" && i + 1 < args.length() {
          min_windows = Some(args[i + 1])
          i = i + 1
        } else if a == "--notify-file" && i + 1 < args.length() {
          notify_file = Some(args[i + 1])
          i = i + 1
        } else if a == "--webhook" && i + 1 < args.length() {
          webhook = Some(args[i + 1])
          i = i + 1
        }
        i = i + 1
      }
      cmd_baseline(
        args[2],
        match_text,
        window,
        sigma,
        min_windows,
        notify_file,
        webhook,
      )
    }
  } else if cmd == "serve" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut ttl : String? = (None : String?)
      let mut every : String? = (None : String?)
      let mut fsck_every : String? = (None : String?)
      let mut once = false
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--once" {
          once = true
        } else if a == "--every" && i + 1 < args.length() {
          every = Some(args[i + 1])
          i = i + 1
        } else if a == "--fsck-every" && i + 1 < args.length() {
          fsck_every = Some(args[i + 1])
          i = i + 1
        } else {
          match ttl {
            None => ttl = Some(a)
            Some(_) => ()
          }
        }
        i = i + 1
      }
      cmd_serve(args[2], args[3], ttl, every, fsck_every, once)
    }
  } else if cmd == "prune" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_prune(args[2], args[3])
    }
  } else if cmd == "prune-bytes" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_prune_bytes(args[2], args[3])
    }
  } else if cmd == "prune-before" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_prune_before(args[2], args[3])
    }
  } else if cmd == "prune-expired" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_prune_expired(args[2], args[3])
    }
  } else if cmd == "prune-superseded" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      cmd_prune_superseded(args[2], args.length() > 3 && args[3] == "dry-run")
    }
  } else if cmd == "ttl-expire" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut dry = false
      let mut json = false
      let mut i = 3
      while i < args.length() {
        if args[i] == "--dry-run" {
          dry = true
        } else if args[i] == "--json" {
          json = true
        }
        i = i + 1
      }
      cmd_ttl_expire(args[2], dry, json)
    }
  } else if cmd == "ttl-audit" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      let mut since : String? = (None : String?)
      let mut until : String? = (None : String?)
      let mut limit : String? = (None : String?)
      let mut json = false
      let mut verify = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--since" && i + 1 < args.length() {
          since = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until = Some(args[i + 1])
          i = i + 1
        } else if a == "--limit" && i + 1 < args.length() {
          limit = Some(args[i + 1])
          i = i + 1
        } else if a == "--json" {
          json = true
        } else if a == "--verify" {
          verify = true
        }
        i = i + 1
      }
      cmd_ttl_audit(args[2], since, until, limit, json, verify)
    }
  } else if cmd == "ha-failover" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut active : String? = (None : String?)
      let other_replicas : Array[String] = []
      let mut json = false
      let mut force = false
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--active" && i + 1 < args.length() {
          active = Some(args[i + 1])
          i = i + 1
        } else if a == "--other-replicas" && i + 1 < args.length() {
          for part in csv_to_bytes_list(args[i + 1]) {
            other_replicas.push(@utf8.decode_lossy(part))
          }
          i = i + 1
        } else if a == "--force" {
          force = true
        } else if a == "--json" {
          json = true
        } else {
          raise @io.IoError::Invalid("unknown ha-failover argument: " + a)
        }
        i = i + 1
      }
      cmd_ha_failover(args[2], args[3], active, other_replicas, json, force)
    }
  } else if cmd == "ha-status" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      // `replica` is optional: `ha-status <dir>` probes one node's role,
      // `ha-status <primary> <replica>` additionally reports the lag.
      let mut replica : String? = (None : String?)
      let mut json = false
      let mut i = 3
      while i < args.length() {
        let a = args[i]
        if a == "--json" {
          json = true
        } else if a.has_prefix("-") {
          raise @io.IoError::Invalid("unknown ha-status argument: " + a)
        } else if replica is None {
          replica = Some(a)
        } else {
          raise @io.IoError::Invalid("unexpected extra argument: " + a)
        }
        i = i + 1
      }
      cmd_ha_status(args[2], replica, json)
    }
  } else if cmd == "ha-rebalance" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_ha_rebalance(
        args[2],
        args[3],
        args.length() > 4 && args[4] == "--json",
      )
    }
  } else if cmd == "ha-watch" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      let mut active : String? = (None : String?)
      let mut interval = 1000
      let mut threshold = 3
      let mut json = false
      let mut once = false
      let mut rebalance_on_return = true
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--active" && i + 1 < args.length() {
          active = Some(args[i + 1])
          i = i + 1
        } else if a == "--interval" && i + 1 < args.length() {
          interval = @string.parse_int(args[i + 1]) catch { _ => 1000 }
          i = i + 1
        } else if a == "--fail-threshold" && i + 1 < args.length() {
          threshold = @string.parse_int(args[i + 1]) catch { _ => 3 }
          i = i + 1
        } else if a == "--json" {
          json = true
        } else if a == "--once" {
          once = true
        } else if a == "--no-rebalance" {
          rebalance_on_return = false
        }
        i = i + 1
      }
      match active {
        Some(link) =>
          cmd_ha_watch(
            args[2],
            args[3],
            link,
            interval,
            threshold,
            json,
            once,
            rebalance_on_return,
          )
        None => raise @io.IoError::Invalid("ha-watch requires --active <link>")
      }
    }
  } else if cmd == "replicate" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "dst")
      let mut follow = false
      let mut allow_trim = false
      let mut i = 4
      while i < args.length() {
        if args[i] == "--follow" {
          follow = true
        } else if args[i] == "--allow-trim" {
          allow_trim = true
        }
        i = i + 1
      }
      cmd_replicate(args[2], args[3], follow, allow_trim)
    }
  } else if cmd == "archive" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "file")
      let mut list = false
      let mut extract = false
      let mut into : String? = (None : String?)
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--list" {
          list = true
        } else if a == "--extract" {
          extract = true
        } else if a == "--into" && i + 1 < args.length() {
          into = Some(args[i + 1])
          i = i + 1
        }
        i = i + 1
      }
      cmd_archive(args[2], args[3], list, extract, into)
    }
  } else if cmd == "merge" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_merge(args[2], args[3])
    }
  } else if cmd == "maintain" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let ttl : String? = if args.length() > 4 {
        Some(args[4])
      } else {
        (None : String?)
      }
      cmd_maintain(args[2], args[3], ttl)
    }
  } else if cmd == "cursor" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      cmd_cursor(args[2], args[3], args[4])
    }
  } else if cmd == "getkey" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_getkey(args[2], args[3])
    }
  } else if cmd == "getkey-live" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      cmd_getkey_live(args[2], args[3], args[4])
    }
  } else if cmd == "get-many" {
    if args.length() < 4 {
      println(USAGE)
    } else if args[3] == "--keys" {
      if args.length() < 5 {
        println(USAGE)
      } else {
        cmd_get_many(args[2], keys_from_file(args[4]))
      }
    } else {
      let keys : Array[Bytes] = []
      let mut i = 3
      while i < args.length() {
        keys.push(@utf8.encode(args[i]))
        i = i + 1
      }
      cmd_get_many(args[2], keys)
    }
  } else if cmd == "has-key" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_has_key(args[2], args[3])
    }
  } else if cmd == "compact" {
    cmd_compact(args[2])
  } else if cmd == "compact-expired" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_compact_expired(args[2], args[3])
    }
  } else if cmd == "tier" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      let mut warm : String? = (None : String?)
      let mut dry = false
      let mut json = false
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--dry-run" {
          dry = true
        } else if a == "--json" {
          json = true
        } else if a == "--warm" && i + 1 < args.length() {
          warm = Some(args[i + 1])
          i = i + 1
        }
        i = i + 1
      }
      cmd_tier(args[2], args[3], warm, dry, json)
    }
  } else if cmd == "compress" {
    let mut algo = "columnar"
    let mut dry = false
    let mut i = 3
    while i < args.length() {
      if args[i] == "dry-run" {
        dry = true
      } else {
        algo = args[i]
      }
      i = i + 1
    }
    cmd_compress(args[2], algo, dry)
  } else if cmd == "cursor-commit" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_cursor_commit(args[2], args[3])
    }
  } else if cmd == "cursor-lag" {
    cmd_cursor_lag(args[2])
  } else if cmd == "cursor-save" {
    if args.length() < 5 {
      println(USAGE)
    } else {
      cmd_cursor_save(args[2], args[3], args[4])
    }
  } else if cmd == "cursor-load" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_cursor_load(args[2], args[3])
    }
  } else if cmd == "cursor-list" {
    if args.length() < 3 {
      println(USAGE)
    } else {
      cmd_cursor_list(args[2])
    }
  } else if cmd == "cursor-drop" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_cursor_drop(args[2], args[3])
    }
  } else if cmd == "export" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "file")
      cmd_export(args[2], args[3])
    }
  } else if cmd == "export-jsonl" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "file")
      let mut mode = "text"
      let mut json = false
      let mut prefix : String? = (None : String?)
      let mut match_text : String? = (None : String?)
      let mut from_ts : String? = (None : String?)
      let mut until_ts : String? = (None : String?)
      let mut require_time = false
      let mut level : String? = (None : String?)
      let mut service : String? = (None : String?)
      let mut host : String? = (None : String?)
      let mut trace : String? = (None : String?)
      let mut timeout : String? = (None : String?)
      let mut i = 4
      while i < args.length() {
        let a = args[i]
        if a == "--prefix" && i + 1 < args.length() {
          prefix = Some(args[i + 1])
          i = i + 1
        } else if a == "--match" && i + 1 < args.length() {
          match_text = Some(args[i + 1])
          i = i + 1
        } else if a == "--from" && i + 1 < args.length() {
          from_ts = Some(args[i + 1])
          i = i + 1
        } else if a == "--until" && i + 1 < args.length() {
          until_ts = Some(args[i + 1])
          i = i + 1
        } else if a == "--level" && i + 1 < args.length() {
          level = Some(args[i + 1])
          i = i + 1
        } else if a == "--service" && i + 1 < args.length() {
          service = Some(args[i + 1])
          i = i + 1
        } else if a == "--host" && i + 1 < args.length() {
          host = Some(args[i + 1])
          i = i + 1
        } else if a == "--trace-id" && i + 1 < args.length() {
          trace = Some(args[i + 1])
          i = i + 1
        } else if a == "--require-time" {
          require_time = true
        } else if a == "--timeout" && i + 1 < args.length() {
          timeout = Some(args[i + 1])
          i = i + 1
        } else if a == "--json" {
          json = true
        } else if a == "text" || a == "base64" {
          mode = a
        } else {
          raise @io.IoError::Invalid("unknown export-jsonl option: " + a)
        }
        i = i + 1
      }
      cmd_export_jsonl(
        args[2],
        args[3],
        mode,
        prefix,
        match_text,
        from_ts,
        until_ts,
        require_time,
        level,
        service,
        host,
        trace,
        timeout,
        json,
      )
    }
  } else if cmd == "purge" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "prefix")
      let mut into : String? = (None : String?)
      let mut json = false
      let mut all = false
      let mut i = 4
      while i < args.length() {
        if args[i] == "--into" && i + 1 < args.length() {
          into = Some(args[i + 1])
          i = i + 1
        } else if args[i] == "--json" {
          json = true
        } else if args[i] == "--all" {
          all = true
        } else {
          raise @io.IoError::Invalid("unknown purge option: " + args[i])
        }
        i = i + 1
      }
      cmd_purge(args[2], args[3], into, json, all)
    }
  } else if cmd == "import" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      reject_option_as_positional(cmd, args[3], "file")
      cmd_import(args[2], args[3])
    }
  } else if cmd == "rbac" {
    if args.length() < 4 {
      println(USAGE)
    } else {
      cmd_rbac(args[2], args[3], args, 4)
    }
  } else if cmd == "quota" {
    let mut recalc = false
    let mut json = false
    let mut i = 3
    while i < args.length() {
      if args[i] == "--recalc" {
        recalc = true
      } else if args[i] == "--json" {
        json = true
      } else {
        raise @io.IoError::Invalid("unknown quota option: " + args[i])
      }
      i = i + 1
    }
    cmd_quota(args[2], recalc, json)
  } else if cmd == "drill" {
    let mut keep = false
    let mut json = false
    for j in 3..<args.length() {
      if args[j] == "--keep" {
        keep = true
      } else if args[j] == "--json" {
        json = true
      } else {
        raise @io.IoError::Invalid("unknown drill option: " + args[j])
      }
    }
    cmd_drill(args[2], keep, json)
  } else if cmd == "selfmon" {
    let mut json = false
    let mut exit_code = false
    let mut bad = ""
    let mut i = 3
    while i < args.length() {
      if args[i] == "--json" {
        json = true
      } else if args[i] == "--exit-code" {
        exit_code = true
      } else if bad == "" {
        bad = args[i]
      }
      i = i + 1
    }
    if bad != "" {
      eprintln("error: unknown selfmon option: " + bad)
      @backend_native.exit_process(1)
    }
    cmd_selfmon(args[2], json, exit_code)
  } else {
    println(USAGE)
  }
}

///|
/// Record one failed command invocation for self-monitoring (6.4): the
/// events in `<dir>/SELFMON_ERRORS` feed the failure-rate gauge so the log
/// system's own breakage surfaces before user-facing breakage. Recording
/// failures are swallowed (best effort, no recursion).
fn selfmon_report_error(args : Array[String], msg : String) -> Unit {
  if args.length() < 3 {
    return
  }
  let cmd = args[1]
  if cmd == "selfmon" {
    // Self-monitoring failures are not operational failures of the store.
    return
  }
  let line = "{\"ts\":" +
    now_ms().to_string() +
    ",\"cmd\":\"" +
    json_escape_str(cmd) +
    "\",\"error\":\"" +
    json_escape_str(msg) +
    "\"}\n"
  ignore(
    @backend_native.append_file(args[2] + "/SELFMON_ERRORS", @utf8.encode(line)) catch {
      _ => ()
    },
  )
}

///|
/// Self-monitoring threshold override (`MOONLOG_SELFMON_<NAME>`, 6.4).

///|
/// Load `<dir>/SELFMON/thresholds` (`NAME=value` per line) so cron jobs can
/// pin thresholds without environment plumbing; malformed lines are ignored.
fn selfmon_load_thresholds(dir : String) -> @hashmap.HashMap[String, Int64] {
  let map : @hashmap.HashMap[String, Int64] = @hashmap.HashMap::HashMap([])
  let data = @backend_native.read_file(dir + "/SELFMON/thresholds")
  let mut start = 0
  let mut i = 0
  while i <= data.length() {
    if i == data.length() || data.at(i).to_int() == 10 {
      let line = @core.slice(data, start, i)
      if line.length() > 0 {
        for pair in @core.parse_kv_pairs(line) {
          let name = bytes_to_string(pair.0)
          let v = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
            _ => -1
          }
          if v >= (0 : Int64) {
            map.set(name, v)
          }
        }
      }
      start = i + 1
    }
    i = i + 1
  }
  map
}

///|
/// Effective self-monitoring threshold: `MOONLOG_SELFMON_<NAME>` overrides the
/// directory file, which overrides the built-in default.
fn selfmon_threshold_cfg(
  cfg : @hashmap.HashMap[String, Int64],
  name : String,
  default : Int64,
) -> Int64 {
  match @env.get_env_var("MOONLOG_SELFMON_" + name) {
    Some(v) => @string.parse_int64(v) catch { _ => default }
    None =>
      match cfg.get(name) {
        Some(v) => v
        None => default
      }
  }
}

///|
/// Effective threshold for a PERCENTAGE gauge (disk warn/crit, failure-rate
/// warn). A value outside 0..100 can never fire: used shares and rates top
/// out at 100, so `DISK_WARN_PCT=150` silently disarmed the whole disk
/// dimension while `quota --json`-style output happily displayed the dead
/// value — the same hand-typed-configuration failure shape M248 closed for
/// quotas. Out-of-range values fall back to the default, symmetric with the
/// loader rejecting negatives.
fn selfmon_threshold_pct(
  cfg : @hashmap.HashMap[String, Int64],
  name : String,
  default : Int64,
) -> Int64 {
  let v = selfmon_threshold_cfg(cfg, name, default)
  if v < (0 : Int64) || v > (100 : Int64) {
    default
  } else {
    v
  }
}

///|
/// Effective threshold for a COUNT/DURATION gauge. Zero or negative values
/// cannot be useful — `pending >= 0` fires forever, `event_lag >= 0` trips on
/// a fresh store, a zero window silently disables the failure-rate feed — and
/// the `MOONLOG_SELFMON_<NAME>` override bypassed the file loader's
/// non-negative filter. Such values fall back to the default instead of
/// arming a permanently-red or permanently-blind gauge.
fn selfmon_threshold_pos(
  cfg : @hashmap.HashMap[String, Int64],
  name : String,
  default : Int64,
) -> Int64 {
  let v = selfmon_threshold_cfg(cfg, name, default)
  if v <= (0 : Int64) {
    default
  } else {
    v
  }
}

///|
fn selfmon_json_fields(line : Bytes) -> Array[(Bytes, Bytes)]? {
  Some(@core.json_object_fields(line)) catch {
    _ => None
  }
}

///|
/// Numeric field of a parsed JSON object as Int64, or -1 when absent.
fn selfmon_field_int64(fields : Array[(Bytes, Bytes)], key : Bytes) -> Int64 {
  for pair in fields {
    if pair.0 == key {
      return @string.parse_int64(@utf8.decode_lossy(pair.1)) catch { _ => -1 }
    }
  }
  -1
}

///|
/// String field of a parsed JSON object, or "" when absent.
fn selfmon_field_str(fields : Array[(Bytes, Bytes)], key : Bytes) -> String {
  for pair in fields {
    if pair.0 == key {
      return @utf8.decode_lossy(pair.1)
    }
  }
  ""
}

///|
/// Whether `name` is a canonical segment file (`<digits>.log`) — mirrors the
/// recovery-side rule so stray `.log` files never skew selfmon gauges.
fn selfmon_is_segment_name(name : String) -> Bool {
  if !name.has_suffix(".log") || name.length() <= 4 {
    return false
  }
  let digits = name[0:name.length() - 4].to_owned()
  for ch in digits {
    let c = ch.to_int()
    if c < 48 || c > 57 {
      return false
    }
  }
  true
}

///|
/// Count JSONL events with `ts >= since` in `path`; returns
/// (matching, total lines).

///|
/// Whether `cmd` is a query/read entry point for the failure-rate gauge.
/// Exports, deletes, configuration changes and audit queries are excluded so
/// they cannot dilute "query failure rate". `cursor` (polling a consumer
/// batch) is a data read like the rest — it was the one audited read entry
/// point missing here, so its failures escaped the numerator while its
/// allows were counted in the denominator: the gauge read too healthy
/// exactly when cursor polling broke.
fn selfmon_is_query_cmd(cmd : String) -> Bool {
  let list : Array[String] = [
    "get", "getkey", "get-many", "getkey-live", "has-key", "scan", "scan-prefix",
    "scan-range", "scan-time", "tail", "follow", "search", "query", "context", "aggregate",
    "cluster", "trend", "alert", "baseline", "dashboard", "anomalies", "watch", "cursor",
    "cursor-lag", "cursor-list", "stats", "partitions",
  ]
  for c in list {
    if c == cmd {
      return true
    }
  }
  false
}

///|
/// Window stats for audited command failures (write failures and selfmon's
/// own failures are excluded), plus the most frequent failing command — the
/// failure-rate numerator and the "what is breaking" pointer.
fn selfmon_error_stats(dir : String, since : Int64) -> (Int32, String, Int32) {
  let data = @backend_native.read_file(dir + "/SELFMON_ERRORS")
  let counts : @hashmap.HashMap[String, Int32] = @hashmap.HashMap::HashMap([])
  let mut fails = 0
  let n = data.length()
  let mut start = selfmon_window_boundary(data, since)
  let mut i = start
  while i <= n {
    if i == n || data.at(i).to_int() == 10 {
      if i > start {
        let line = @core.slice(data, start, i)
        match selfmon_json_fields(line) {
          Some(fields) =>
            if selfmon_field_int64(fields, b"ts") >= since {
              let cmd = selfmon_field_str(fields, b"cmd")
              if selfmon_is_query_cmd(cmd) {
                fails = fails + 1
                bump_string(counts, cmd)
              }
            }
          None => ()
        }
      }
      start = i + 1
    }
    i = i + 1
  }
  let mut top_cmd = ""
  let mut top_count = 0
  for k in counts.keys() {
    match counts.get(k) {
      Some(c) =>
        if c > top_count {
          top_cmd = k
          top_count = c
        }
      None => ()
    }
  }
  (fails, top_cmd, top_count)
}

///|
/// Fast window prefilter for machine-written JSONL rows: rows produced by
/// this binary start with `{"ts":<digits>,`, so the leading timestamp can be
/// read without a JSON parse. Returns -1 when the fast path does not apply
/// (foreign or hand-edited rows) — the caller then falls back to a full
/// parse, so the prefilter only skips rows, it never misclassifies them.
fn selfmon_line_ts(line : Bytes) -> Int64 {
  if line.length() < 7 {
    return -1
  }
  let p0 = line.at(0).to_int()
  let p1 = line.at(1).to_int()
  let p2 = line.at(2).to_int()
  let p3 = line.at(3).to_int()
  let p4 = line.at(4).to_int()
  let p5 = line.at(5).to_int()
  // {"ts":
  if p0 != 123 || p1 != 34 || p2 != 116 || p3 != 115 || p4 != 34 || p5 != 58 {
    return -1
  }
  let n = line.length()
  let mut j = 6
  let mut v : Int64 = 0L
  while j < n {
    let c = line.at(j).to_int()
    if c >= 48 && c <= 57 {
      v = v * 10L + (c - 48).to_int64()
      j = j + 1
    } else {
      break
    }
  }
  if j == 6 {
    return -1
  }
  v
}

///|
/// Locate the byte offset where the in-window tail begins. Both JSONL feeds
/// the selfmon gauges read (AUDIT, SELFMON_ERRORS) are written in append
/// order — ts non-decreasing — so the rows inside a trailing window cluster
/// at the end of the file. Scans backwards row by row until a row's leading
/// `{"ts":<digits>` falls below `since` and returns that row's start offset;
/// the caller then parses only the tail. Returns 0 when the fast path
/// cannot apply (foreign rows, non-monotonic history) so the caller scans
/// the whole file — the backward pass only skips rows, it never skips a
/// row the forward parse would have counted.
fn selfmon_window_boundary(data : Bytes, since : Int64) -> Int32 {
  let n = data.length()
  // Whole-file fast path: rows are appended in ts order, so a first row
  // already at or after `since` means every row is in-window — skip the
  // backward pass entirely (a freshly rotated trail is wholly in-window,
  // and the backward scan would otherwise re-walk the entire file for
  // nothing). A foreign first row takes the conservative full scan.
  let head = selfmon_line_ts(@core.slice(data, 0, if n < 64 { n } else { 64 }))
  if head >= 0 {
    if head >= since {
      return 0
    }
  } else {
    return 0
  }
  let mut end = n
  while end > 0 && data.at(end - 1).to_int() == 10 {
    end = end - 1
  }
  let mut boundary = 0
  let mut scanning = true
  while scanning && end > 0 {
    let mut j = end - 1
    while j >= 0 && data.at(j).to_int() != 10 {
      j = j - 1
    }
    let p = j + 1
    let ts = selfmon_line_ts(@core.slice(data, p, end))
    if ts < 0 {
      scanning = false
      boundary = 0
    } else if ts < since {
      // This row is outside the window: the in-window tail starts after
      // this row's trailing newline, i.e. at `end + 1` (`end` points at
      // that newline; when the file has no trailing newline this row is
      // the last one, so nothing after it is in-window and the boundary
      // is the file end).
      scanning = false
      boundary = if end < n { end + 1 } else { n }
    } else {
      end = j
    }
  }
  boundary
}

///|
/// Window count of allowed audit events in one audit file. The backward
/// window-boundary pass skips out-of-window rows without a per-byte row
/// loop; in-window rows pay a JSON parse so counting semantics match
/// `audit_parse` for machine-written rows, and foreign rows take the same
/// parse path.
fn selfmon_count_window_allows(path : String, since : Int64) -> Int32 {
  let data = @backend_native.read_file(path)
  let n = data.length()
  let mut start = selfmon_window_boundary(data, since)
  let mut allowed = 0
  let mut i = start
  while i <= n {
    if i == n || data.at(i).to_int() == 10 {
      if i > start {
        let line = @core.slice(data, start, i)
        match selfmon_json_fields(line) {
          Some(fields) => {
            let mut row_ts = -1L
            let mut allow = false
            let mut action = ""
            for pair in fields {
              if pair.0 == b"ts" {
                row_ts = @string.parse_int64(@utf8.decode_lossy(pair.1)) catch {
                  _ => -1L
                }
              } else if pair.0 == b"decision" {
                allow = pair.1 == b"allow"
              } else if pair.0 == b"action" {
                action = @utf8.decode_lossy(pair.1)
              }
            }
            if allow && row_ts >= since && selfmon_is_query_cmd(action) {
              allowed = allowed + 1
            }
          }
          None => ()
        }
      }
      start = i + 1
    }
    i = i + 1
  }
  allowed
}

///|
/// Window count of allowed audit events across the live trail and its
/// rotations (M172) — the failure-rate denominator. Zero when auditing is not
/// in force. Reads the raw files with the ts prefilter instead of
/// materialising every row as a parsed String: after the 64 MiB auto-rotate
/// threshold (6.3) a long-lived directory must not make the periodic sweep
/// cost O(entire history) parses.
fn selfmon_audit_allows(dir : String, since : Int64) -> Int32 {
  let mut allowed = 0
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let rotated : Array[(Int32, String)] = []
  for n in names {
    if n.has_prefix("AUDIT.") {
      let s = @string.parse_int(n[6:n.length()].to_owned()) catch { _ => -1 }
      if s > 0 {
        rotated.push((s, n))
      }
    }
  }
  rotated.sort_by(fn(a, b) { b.0.compare(a.0) })
  for item in rotated {
    allowed = allowed + selfmon_count_window_allows(dir + "/" + item.1, since)
  }
  allowed = allowed + selfmon_count_window_allows(dir + "/AUDIT", since)
  allowed
}

///|
fn selfmon_newest_segment_age_ms(dir : String) -> Int64 {
  let names = @backend_native.list_dir(dir) catch { _ => [] }
  let mut newest : String? = None
  for name in names {
    if selfmon_is_segment_name(name) {
      match newest {
        Some(cur) => if name > cur { newest = Some(name) }
        None => newest = Some(name)
      }
    }
  }
  match newest {
    Some(name) => {
      let mtime = @backend_native.file_mtime_ns(dir + "/" + name)
      if mtime < 0 {
        return -1
      }
      let age = now_ms() - mtime / 1000000
      if age < 0 {
        0
      } else {
        age
      }
    }
    None => -1
  }
}

///|
/// Latest writer snapshot under `<dir>/SELFMON` (max ts across writers):
/// (writer, ts, pending, head_lag_ms, backlog_alerts, corrupt_snapshots);
/// all -1/"" when no writer has ever reported, corrupt counting the
/// snapshot files that exist but cannot be parsed — a corrupt snapshot is
/// exactly what a crash mid-write leaves behind, so "files present but
/// unreadable" must surface (unknown) instead of reading as "no writer".
fn selfmon_latest_snapshot(
  dir : String,
) -> (String, Int64, Int64, Int64, Int64, Int32) {
  let names = @backend_native.list_dir(dir + "/SELFMON") catch { _ => [] }
  let mut best_writer = ""
  let mut best_ts : Int64 = -1
  let mut best_pending : Int64 = -1
  let mut best_lag : Int64 = -1
  let mut best_alerts : Int64 = -1
  let mut corrupt : Int32 = 0
  for name in names {
    if name.has_suffix(".json") {
      let data = @backend_native.read_file(dir + "/SELFMON/" + name)
      match selfmon_json_fields(data) {
        Some(fields) => {
          let ts = selfmon_field_int64(fields, b"ts")
          if ts > best_ts {
            best_ts = ts
            best_writer = selfmon_field_str(fields, b"writer")
            best_pending = selfmon_field_int64(fields, b"pending")
            best_lag = selfmon_field_int64(fields, b"head_lag_ms")
            best_alerts = selfmon_field_int64(fields, b"backlog_alerts")
          } else if ts < 0 {
            // Parses but carries no timestamp — a snapshot that cannot be
            // judged for freshness is no usable snapshot.
            corrupt = corrupt + 1
          }
        }
        None => corrupt = corrupt + 1
      }
    }
  }
  if best_ts < 0 {
    return ("", -1, -1, -1, -1, corrupt)
  }
  (best_writer, best_ts, best_pending, best_lag, best_alerts, corrupt)
}

///|
/// Age (ms) of the newest event timestamp in the directory — collection
/// latency. A fresh segment mtime proves the writer is alive, but stale event
/// timestamps mean the source stopped feeding. -1 when there is no data yet.
fn selfmon_event_lag_ms(dir : String) -> Int64? {
  // None = measurement skipped because the writer lock was busy (a long
  // exclusive operation like backup/maintain holds it) — surfaced as
  // "unknown", never silently ok. Some(-1) = no data yet.
  if !@backend_native.file_exists(dir + "/MANIFEST") {
    return Some(-1)
  }
  run_read_snapshot(
    dir,
    log => {
      let mut lag : Int64 = -1
      // Walk backwards from the newest segment: a freshly rolled empty tail
      // segment must not mask the age of the data in the previous one.
      let mut idx = log.segments.length() - 1
      while idx >= 0 && lag < 0 {
        let seg = log.segments[idx]
        if seg.record_count > 0 && seg.max_ts > (0 : Int64) {
          let age = now_ms() - seg.max_ts
          lag = if age >= 0 { age } else { 0 }
        }
        idx = idx - 1
      }
      Some(lag)
    },
    lock_timeout=250,
  ) catch {
    _ => None
  }
}

///|
/// Best-effort trim of `<dir>/SELFMON_ERRORS` (6.4 third pass): the error
/// feed only serves the windowed failure-rate numerator, so out-of-window
/// rows are dead weight — and a sustained failure storm grows the file
/// without bound exactly when the sweep must stay fast. When the file
/// reaches the cap the sweeper rewrites it to the in-window rows under a
/// non-blocking exclusive lock; a busy lock (a writer mid-append) skips the
/// trim until the next sweep. O_APPEND appends racing a trim land after the
/// rewritten content, so no event is lost. `SELFMON_ERRORS_MAX_BYTES` (or
/// the SELFMON/thresholds key) overrides the 16 MiB cap; 0 disables.
fn selfmon_trim_errors(dir : String, cutoff : Int64, cap : Int64) -> Unit {
  if cap <= 0L {
    return
  }
  let path = dir + "/SELFMON_ERRORS"
  let sz = @backend_native.file_size(path)
  if sz < cap {
    return
  }
  let lock = Some(@backend_native.DirLock::acquire_timeout(dir, true, 0)) catch {
    _ => None
  }
  match lock {
    Some(l) => {
      let data = @backend_native.read_file(path)
      let n = data.length()
      let out = @buffer.Buffer::Buffer()
      let mut start = 0
      let mut i = 0
      while i <= n {
        if i == n || data.at(i).to_int() == 10 {
          if i > start {
            let line = @core.slice(data, start, i)
            let ts = selfmon_line_ts(line)
            // A row whose leading ts cannot be read (hand-edited or crash-
            // truncated) is kept: the trim only drops rows it can PROVE are
            // out-of-window, matching the window-boundary philosophy of
            // skipping without misclassifying — losing a failure record is
            // worse than keeping a stray line.
            if ts < 0 || ts >= cutoff {
              out.write_bytes(line)
              out.write_bytes(b"\n")
            }
          }
          start = i + 1
        }
        i = i + 1
      }
      ignore(@backend_native.write_file(path, out.to_bytes()) catch { _ => () })
      l.release()
    }
    None => ()
  }
}

///|
/// Self-monitoring (6.4): one independent health sweep over `dir` — disk
/// watermark, writer backlog snapshot, ingest staleness, command failure
/// rate and basic segment/manifest sanity — so the log system's own
/// failures surface before user commands break. Prints `STATUS=ok|warn|crit`
/// first (greppable by cron-style schedulers); `--json` emits the same
/// result structured, per-dimension status and thresholds included.
/// `--exit-code` maps ok/warn/crit to 0/1/2 so schedulers can judge the
/// sweep without parsing output. Deep on-disk verification stays with
/// `fsck`. A sweep of a missing directory is a warning, not a clean bill:
/// monitoring a deleted or mistyped path silently reporting ok would defeat
/// the whole dimension.
fn cmd_selfmon(dir : String, json : Bool, exit_code : Bool) -> Unit {
  let now = now_ms()
  let cfg = selfmon_load_thresholds(dir)
  let disk_warn = selfmon_threshold_pct(cfg, "DISK_WARN_PCT", 80)
  let mut disk_crit = selfmon_threshold_pct(cfg, "DISK_CRIT_PCT", 90)
  // An inverted pair (crit below warn) would fire crit at levels the
  // operator still considers healthy — clamp crit to never cross warn.
  if disk_crit < disk_warn {
    disk_crit = disk_warn
  }
  let backlog_warn = selfmon_threshold_pos(cfg, "BACKLOG_WARN", 1000)
  let lag_warn = selfmon_threshold_pos(cfg, "LAG_WARN_MS", 5000)
  let stale_warn = selfmon_threshold_pos(cfg, "STALE_MS", 300000)
  let fails_warn = selfmon_threshold_pos(cfg, "FAILS_WARN", 10)
  let window = selfmon_threshold_pos(cfg, "WINDOW_MS", 300000)
  let active_window = selfmon_threshold_pos(cfg, "ACTIVE_WINDOW_MS", 60000)
  let event_lag_warn = selfmon_threshold_pos(cfg, "EVENT_LAG_MS", 300000)
  let fail_rate_warn = selfmon_threshold_pct(cfg, "FAIL_RATE_WARN_PCT", 50)
  let since = now - window

  // --- disk watermark (6.4) ---
  let avail = @backend_native.fs_bytes_available(dir)
  let total = @backend_native.fs_bytes_total(dir)
  let dir_bytes = dir_log_bytes(dir)
  let mut disk_used : Int64 = -1
  if total > 0 && avail >= 0 {
    disk_used = (total - avail) * 100 / total
  }
  // A filesystem stat that cannot be read is "no data", not "healthy" —
  // the same distinction M176 drew for a lock-busy probe. -1 doing double
  // duty as both is how a dimension goes silently blind.
  let mut disk_status = if disk_used < (0 : Int64) { "unknown" } else { "ok" }
  if disk_used >= disk_crit {
    disk_status = "crit"
  } else if disk_used >= disk_warn {
    disk_status = "warn"
  }

  // --- writer backlog snapshot (6.4) ---
  let (writer, snap_ts, pending, head_lag, alerts, corrupt_snaps) = selfmon_latest_snapshot(
    dir,
  )
  let snapshot_present = snap_ts >= 0
  let snapshot_age = if snapshot_present { now - snap_ts } else { -1 }
  let writer_active = snapshot_present && snapshot_age <= active_window
  let writer_stale = snapshot_present && !writer_active
  // A graceful shutdown writes pending=0, so a stale snapshot with pending>0
  // means a crash left accepted-but-unwritten data behind — alert even after
  // the writer is no longer active.
  let mut backlog_status = "ok"
  if snapshot_present &&
    (
      pending >= backlog_warn ||
      head_lag >= lag_warn ||
      (writer_stale && pending > 0)
    ) {
    // The comment above promised this case; the condition only looked at the
    // full backlog threshold, so a crashed writer that left 5 acked-but-
    // unwritten rows read [ok] (5 < 1000) even though the snapshot was stale
    // — exactly the residue a crash hides.
    backlog_status = "warn"
  } else if corrupt_snaps > 0 {
    // Snapshot files exist but at least one does not parse. A crash
    // mid-write leaves exactly that behind, and an older intact snapshot
    // next to it must not be treated as the current writer state: the
    // freshest evidence is unreadable, so the dimension is "unknown" (the
    // top-level verdict turns that into warn), never a clean ok.
    backlog_status = "unknown"
  }

  // --- ingest staleness (6.4): an active writer whose newest segment is
  // aging past the threshold means collection stalled — alert even though
  // nothing has failed yet. ---
  let seg_age = selfmon_newest_segment_age_ms(dir)
  let mut stale_status = "ok"
  if writer_active && seg_age >= 0 && seg_age >= stale_warn {
    stale_status = "warn"
  }

  // --- collection latency (6.4): newest event age is independent of the
  // segment mtime, so a source that stops feeding is detected while the
  // writer is still alive. ---
  let event_lag_opt = selfmon_event_lag_ms(dir)
  let event_lag = match event_lag_opt {
    Some(v) => v
    None => -1
  }
  let event_lag_degraded = match event_lag_opt {
    None => true
    Some(_) => false
  }
  let mut ingest_status = if event_lag >= 0 && event_lag >= event_lag_warn {
    "warn"
  } else {
    "ok"
  }
  if event_lag_degraded {
    ingest_status = "unknown"
  }

  // --- command failure rate (6.4) ---
  let (fails, top_error_cmd, top_error_count) = selfmon_error_stats(dir, since)
  let attempts = if audit_enabled(dir) {
    selfmon_audit_allows(dir, since)
  } else {
    0
  }
  let fail_rate : Int64 = if attempts > 0 {
    let r = fails.to_int64() * (100 : Int64) / attempts.to_int64()
    if r > (100 : Int64) {
      (100 : Int64)
    } else {
      r
    }
  } else {
    (0 : Int64)
  }
  let mut failures_status = "ok"
  if fails.to_int64() >= fails_warn ||
    (attempts > 0 && fail_rate >= fail_rate_warn) {
    failures_status = "warn"
  }

  // --- segment/manifest sanity ---
  // A sweep of a missing directory (deleted store, mistyped path) must not
  // report a clean bill — every other gauge reads as "no data" there.
  let dir_present = @backend_native.file_exists(dir)
  let manifest_present = @backend_native.file_exists(dir + "/MANIFEST")
  let dir_names = @backend_native.list_dir(dir) catch { _ => [] }
  let mut segs = 0
  for name in dir_names {
    if selfmon_is_segment_name(name) {
      segs = segs + 1
    }
  }
  let mut segments_status = "ok"
  if !dir_present {
    segments_status = "warn"
  } else if !manifest_present && segs > 0 {
    segments_status = "warn"
  }

  let mut status = "ok"
  if disk_status == "crit" {
    status = "crit"
  } else if disk_status == "warn" ||
    backlog_status == "warn" ||
    stale_status == "warn" ||
    ingest_status == "warn" ||
    failures_status == "warn" ||
    segments_status == "warn" {
    status = "warn"
  }
  // Unknown is not healthy: a filesystem stat that failed, a lock-busy
  // collection probe or a corrupt writer snapshot means the sweep could not
  // see that dimension, and "STATUS=ok / exit 0" would hide the very blind
  // spot this monitor exists for. A warn verdict keeps a human in the loop
  // without claiming a disk/crit condition.
  if status != "crit" &&
    (
      disk_status == "unknown" ||
      backlog_status == "unknown" ||
      ingest_status == "unknown"
    ) {
    status = "warn"
  }

  if json {
    println(
      "{\"status\":\"" +
      status +
      "\",\"window_ms\":" +
      window.to_string() +
      ",\"disk\":{\"fs_used_pct\":" +
      disk_used.to_string() +
      ",\"avail_bytes\":" +
      avail.to_string() +
      ",\"dir_bytes\":" +
      dir_bytes.to_string() +
      ",\"warn_pct\":" +
      disk_warn.to_string() +
      ",\"crit_pct\":" +
      disk_crit.to_string() +
      ",\"status\":\"" +
      disk_status +
      "\"},\"backlog\":{\"writer\":\"" +
      writer +
      "\",\"writer_active\":" +
      (if writer_active { "true" } else { "false" }) +
      ",\"pending\":" +
      pending.to_string() +
      ",\"head_lag_ms\":" +
      head_lag.to_string() +
      ",\"backlog_alerts\":" +
      alerts.to_string() +
      ",\"snapshot_age_ms\":" +
      snapshot_age.to_string() +
      ",\"writer_stale\":" +
      (if writer_stale { "true" } else { "false" }) +
      ",\"corrupt_snapshots\":" +
      corrupt_snaps.to_string() +
      ",\"pending_warn\":" +
      backlog_warn.to_string() +
      ",\"lag_warn_ms\":" +
      lag_warn.to_string() +
      ",\"status\":\"" +
      backlog_status +
      "\"},\"ingest\":{\"event_lag_ms\":" +
      event_lag.to_string() +
      ",\"threshold_ms\":" +
      event_lag_warn.to_string() +
      ",\"status\":\"" +
      ingest_status +
      "\",\"degraded\":" +
      (if event_lag_degraded { "true" } else { "false" }) +
      "},\"stale\":{\"last_data_age_ms\":" +
      seg_age.to_string() +
      ",\"threshold_ms\":" +
      stale_warn.to_string() +
      ",\"writer_active\":" +
      (if writer_active { "true" } else { "false" }) +
      ",\"status\":\"" +
      stale_status +
      "\"},\"failures\":{\"window_failures\":" +
      fails.to_string() +
      ",\"window_attempts\":" +
      attempts.to_string() +
      ",\"fail_rate_pct\":" +
      fail_rate.to_string() +
      ",\"fails_warn\":" +
      fails_warn.to_string() +
      ",\"rate_warn_pct\":" +
      fail_rate_warn.to_string() +
      ",\"top_error_cmd\":\"" +
      json_escape_str(top_error_cmd) +
      "\",\"top_error_count\":" +
      top_error_count.to_string() +
      ",\"status\":\"" +
      failures_status +
      "\"},\"segments\":{\"manifest\":" +
      (if manifest_present { "true" } else { "false" }) +
      ",\"dir_present\":" +
      (if dir_present { "true" } else { "false" }) +
      ",\"count\":" +
      segs.to_string() +
      ",\"status\":\"" +
      segments_status +
      "\"}}",
    )
  } else {
    println("STATUS=" + status)
    println(
      "disk: fs_used_pct=" +
      disk_used.to_string() +
      " avail_bytes=" +
      avail.to_string() +
      " dir_bytes=" +
      dir_bytes.to_string() +
      " [" +
      disk_status +
      "]",
    )
    println(
      "backlog: writer=" +
      writer +
      " pending=" +
      pending.to_string() +
      " head_lag_ms=" +
      head_lag.to_string() +
      " alerts=" +
      alerts.to_string() +
      " snapshot_age_ms=" +
      snapshot_age.to_string() +
      " writer_stale=" +
      (if writer_stale { "true" } else { "false" }) +
      " corrupt=" +
      corrupt_snaps.to_string() +
      " [" +
      backlog_status +
      "]",
    )
    println(
      "ingest: event_lag_ms=" +
      event_lag.to_string() +
      " threshold_ms=" +
      event_lag_warn.to_string() +
      (if event_lag_degraded { " lock_busy=true" } else { "" }) +
      " [" +
      ingest_status +
      "]",
    )
    println(
      "stale: last_data_age_ms=" +
      seg_age.to_string() +
      " writer_active=" +
      (if writer_active { "true" } else { "false" }) +
      " [" +
      stale_status +
      "]",
    )
    println(
      "failures: window_ms=" +
      window.to_string() +
      " failures=" +
      fails.to_string() +
      " attempts=" +
      attempts.to_string() +
      " fail_rate_pct=" +
      fail_rate.to_string() +
      (if top_error_cmd != "" {
        " top=" + top_error_cmd + "x" + top_error_count.to_string()
      } else {
        ""
      }) +
      " [" +
      failures_status +
      "]",
    )
    println(
      "segments: dir=" +
      (if dir_present { "present" } else { "missing" }) +
      " manifest=" +
      (if manifest_present { "present" } else { "missing" }) +
      " count=" +
      segs.to_string() +
      " [" +
      segments_status +
      "]",
    )
  }
  // Best-effort SELFMON_ERRORS trim: a failure storm grows the error feed
  // without bound exactly when the sweep must stay fast; the cap keeps the
  // file near the window it actually serves.
  let errors_cap = selfmon_threshold_cfg(
    cfg, "SELFMON_ERRORS_MAX_BYTES", 16777216L,
  )
  selfmon_trim_errors(dir, since, errors_cap)
  if exit_code {
    let code = if status == "ok" { 0 } else if status == "warn" { 1 } else { 2 }
    @backend_native.exit_process(code)
  }
}

///|
fn main {
  let args = @env.args()
  dispatch(args) catch {
    @io.IoError::Closed => {
      eprintln("error: io closed")
      selfmon_report_error(args, "io closed")
      @backend_native.exit_process(1)
    }
    @io.IoError::OutOfBounds(o) => {
      eprintln("error: out of bounds " + o.to_string())
      selfmon_report_error(args, "out of bounds " + o.to_string())
      @backend_native.exit_process(1)
    }
    @io.IoError::Corrupt(o) => {
      eprintln("error: corrupt at " + o.to_string())
      selfmon_report_error(args, "corrupt at " + o.to_string())
      @backend_native.exit_process(1)
    }
    @io.IoError::Syscall(c) => {
      eprintln("error: syscall " + c.to_string())
      selfmon_report_error(args, "syscall " + c.to_string())
      @backend_native.exit_process(1)
    }
    @io.IoError::Invalid(m) => {
      eprintln("error: " + m)
      // Quota rejections (6.2) are expected tenant behavior, not store
      // breakage — keep them out of the failure-rate gauge.
      if !@core.bytes_contains(@utf8.encode(m), b"quota exceeded") {
        selfmon_report_error(args, m)
      }
      @backend_native.exit_process(1)
    }
  }
}
