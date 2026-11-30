# moonbitLog-StructuredDB

用 [MoonBit](https://www.moonbitlang.com/) 从零构建的 **Append-Only Event Log** 日志数据库：只追加、offset 单调、可持久化、可重放；删除以 tombstone 表达而非原地改写。

内存后端（`backend_mem`）可在 wasm/js 运行，native 文件后端（`backend_native`，C stub FFI）提供真实持久化；同一套 `log`/`segment` 逻辑通过 `io` 抽象运行在两种后端之上。

## 特性

### 存储引擎

- **只追加多段日志**：记录写入后不再修改，逻辑 offset 全局单调递增；`Log` 按 `roll_size` 滚动切段，已 roll 段不可变。
- **稀疏索引**：每段内嵌按间隔采样的稀疏索引（间隔随 `roll_size` 自适应），点查与范围扫描先定位再顺序前进。
- **崩溃恢复**：顺序解码，遇到 torn/CRC 失败的尾部即截断到最后一个完好边界并重建索引与计数；`recover_log_dir` 可恢复整个目录。
- **Tombstone 与保留策略**：`Log::delete` 追加删除标记；`drop_before`/`retain_last`/`retain_max_bytes`/`retain_before` 以整段回收旧数据。
- **持久化策略**：`SyncPolicy` 支持 `Never`/`Always`/`Batch`；单条命令默认 `Always`（返回即已 fsync），批量入口（put-batch/ingest/http）每批一次 fsync；`MOONLOG_SYNC` 可覆盖。
- **消费游标**：`ConsumerCursor` 保存已提交读位置，按批 `poll`、可续读，支持持久化到 `CURSOR`/`CURSOR.<name>`。
- **KV 逻辑视图与 compaction**：`KeyIndex` 增量维护 key→最新值，`Log::snapshot` 折叠 live 记录，`compact` 重写目录。
- **并发安全**：native 后端基于 `flock` 目录锁（写者独占 / 读者共享），CLI 写入与 `compact`/`prune` 互斥，读者总是看到一致的 offset 快照。
- **流式遍历**：`for_each`/`for_each_while`/`for_each_time_range` 零物化遍历，大结果集不占内存。

### 采集与接入（1.x）

- **`ingest` 采集**：`lines`/`kv`/`json`/`template` 四种解析，字段可提升为记录键；位点持久化为命名游标（路径编码，同名文件不串断点），支持断点续采；源不存在/是目录直接报错；轮转按文件身份 + 已消费尾部签名判定（新文件更大或文件系统复用 inode 时同样从 0 重采），签名随游标持久化，重启后仍生效。
- **多源接入**：本地 agent（`ingest --follow`，SIGTERM 优雅退出并打印终态）、离线批量（`--once`，按 4MB 块流式读取，超大文件内存不随体积增长）、HTTP 推送（`http` 网关：`/`、`/push`、`/health`、`/stats`；`Content-Length` 与 `Transfer-Encoding: chunked` 均可，无长度 body 返回 411、空体 400，超出长度的字节不并入本条）、消息队列（`ingest --fifo`，只接受命名管道，普通文件/目录在启动时直接报错；写者关闭时无换行的末行也入库，不与下一个写者拼接；SIGTERM 会冲刷已从管道读入的尾行）。
- **缓冲与背压**：HTTP 入站有界队列（行容量 + 可选 `--queue-bytes` 字节预算），入队返回 202、满返回 429 + Retry-After、单请求超行容量或字节预算返回 413（提示拆分，避免永远重试的 429）；积压告警 `WARN/RESOLVED` 同时按行阈值与字节阈值触发（阈值随队列容量缩放，超出容量的显式阈值自动收敛到容量-1，满队列必有告警）；drain 失败的批次留在队头重试（已 202 的数据不丢），单次 `ERROR`/`RESOLVED` 与 `/stats` 的 `drain_errors` 可观测；单个请求失败回 500 不杀服务；SIGTERM 有界 drain（10s），仍有未落盘数据时打印 `UNPERSISTED` 并 exit 1。
- **吞吐**：`append_batch` 是一个批量提交——`Always`/`Batch` 都只在批末 fsync 一次（单条 `append` 保持逐条持久化语义），配合 `--batch` 分批；记录 CRC 改为 8 字节切片查表；`bench-write` 两阶段校验无丢失，QPS 只计写入路径、最终 flush 单列，`--target-qps N` 可直接做吞吐验收（未达标 exit 1）。
- **幂等与重放**：`--idempotent` 内容等值去重；`--dedup-id`/`--dedup-field` 显式唯一 ID（长驻 HTTP/agent 每个窗口增量刷新日志尾部与 `DEDUP` 尾部，跨进程也能看到对方写入的 ID，重复投递不会因“启动时加载一次”而重写）；`X-Batch-Id`/`--batch-id` 整批去重，批次按角色命名空间隔离，且只在整批数据真正落盘后确认（202 后崩溃/未 drain 的重放会重新入库而不是被误跳过；在途重复直接返回 duplicate，不重复入队）。状态存于 `DEDUP`/`BATCHES`，随备份迁移；`compact`/`compact-expired`/`purge` 重排 offset 时会清空 `DEDUP`（其行内 offset 已失效），下次从 value 内嵌的 `__uid=` 全量重建，崩溃截断的半行被忽略；BATCHES 无内嵌副本（删除即批次历史丢失）。
- **源头采样**：`--min-level`（级别词/字段名/值均大小写不敏感；自动识别 `level`/`severity`/`severity_text`/`severity_number`（OTel 数字 1-24）/`lvl`/`loglevel` 与嵌套 `log.level`，纯文本识别行首 `ERROR`/`[WARN]`/`INFO:` 及时间戳后 token）、`--sample-rate`（FNV-1a 确定性）、`--include`/`--exclude`；采样在入站执行一次；显式 `--sample-rate 100` 也会出现在 `/stats` 的 `sampling` 块中（不再显示 `null`），该块同时给出总保留率与 `--sample-rate` 的实际生效率（`rate_dropped`/`rate_keep_pct`；没有行到达比例决策时 `rate_keep_pct=100`，避免把级别过滤误报成采样丢弃）。

### 解析与规范化（2.x）

- **结构化解析**：`--format json` 递归展平嵌套对象为点号字段，并容忍容器/CRI 前缀或尾随文本（定位第一个平衡 `{...}`，查询侧同样生效）；超过 2^53 的大整数（雪花 ID、纳秒时间戳）保留原始十进制文本，不再被 Double 舍入（如 `9007199254740993` 不再变成 `...992`），普通数字仍规范化（`1.0`→`1`、`1e3`→`1000`）以便时间戳解析；`--template` 为受限 Grok 子集（零依赖、线性回溯）：`<name>`/`<name:pattern>`，pattern 支持多 token（`\d+\.\d+\.\d+\.\d+`、`\d+-\d+-\d+ \d+:\d+:\d+,\d+`）、字符类/量词/非贪婪，`-` 作为缺失值不再整行丢弃；`parse-check` 离线校验，`--expect name[=value]` 做逐值准确率（不再只看字段数）。JSON 记录的 value 在查询侧自动展平（含包装前缀）；模板字段要参与结构化查询需 `--schema` 或 `--value-field`。
- **统一 Schema**：`--schema` 将字段归一到时间戳/级别/服务名/主机/trace_id/消息六类，服务名提升为记录键，字段名大小写与 `.`/`-`/`_`/`@` 归一，并剥离 `resource`/`attributes`/`kubernetes`/`log`/`error` 等容器前缀；别名覆盖 `@timestamp`/`eventTime`/`created_at`、`level`/`loglevel`/`severity(_text/_number)`/`lvl`、`service(.name)`/`app`/`application`/`svc`/`component`、`host(.name)`/`hostname`/`server`/`machine`/`node`、`trace_id`/`trace.id`、`message`/`msg`/`log`/`body`/`text`/`content` 等；级别数字按字段口径归一（`severity_number` 用 OTel 1-24，`level`/`loglevel` 用 log4j/Python 10-60，`priority` 用 syslog 0-7）为 debug/info/warn/error/fatal 词形，`--level`/`--level-min` 与 `--indexed` 下推结果一致；服务/主机/trace_id 过滤大小写不敏感。
- **时间规范化**：数字按位数识别精度（s/ms/µs/ns），小数秒与 ISO-8601（日期、`T`/空格、可选秒、`.`/`,` 小数秒、`Z`/`±HH:MM`/`±HHMM`/`UTC` 等时区）统一归一到 UTC epoch 毫秒；`--clock-skew`/`--clock-skew-field` 补偿全局/逐记录采集端漂移；`query --sort-by-time` 按事件时间排序，`--limit` 在排序后截取（乱序到达时仍返回最早的 N 条，而不是最先到达的 N 条）；schema 时间戳不可解析而回退到到达时间时计入 `ts_fallback` 并在 ingest 摘要中提示。
- **脱敏与富化**：`--mask` 在写入前掩码敏感字段名（含 `user_password`/`access_token`/`client_secret` 等复合名）与已知令牌（`sk-`/`AKIA`/`ghp_`/`xox?-`）、Bearer/JWT、手机号（含 `+86`/`86` 前缀与 `-`/空格分隔）、证件号、Luhn 卡号、长 hex；`put`/`put-batch`/`ingest`/`http` 统一应用目录 `MASK`/`META` 策略，`put`/`put-batch` 也支持显式 `--mask`/`--mask-fields`/`--meta`；`--meta`（或 `META` 策略）追加 env/version/region 等元数据，显式 `--meta` 覆盖策略。

### 存储治理（3.x）

- **时间分区**：`--partition day|hour|off` 按事件时间桶自动滚动建段，单段大小由 `partition-policy --roll-size N`（`<dir>/PARTITION` 第二行）控制；策略持久化后所有写入路径自动沿用（含 `put-if`/`delete`/`import`，显式 `--partition` 仍可覆盖）；`partitions` 按天/小时汇总每桶段数、记录数与时间跨度。
- **倒排 + 字段列索引**：段级 `.inv` sidecar（懒构建、原子落盘、CRC 校验），支持词级倒排、字段等值/范围 posting、中文 unigram；sidecar v6 使用 front coding + delta varint 压缩，字段列与查询过滤共用同一提取契约（`value_fields`：JSON 直写、容器包装、尾随 meta kv 全形态）。sidecar 按需加载且只解码查询需要的一半（`query --indexed` 只读字段表、`search --inverted` 只读 term 表，另一半跳过分配），`stats`/写入/普通扫描不再触碰索引；`--contains` 先用原始 value 做子串预过滤，避免为未命中记录解析 JSON/kv 字段。首次索引查询会懒构建缺失段的 sidecar（一次性，可先 `maintain` 预热）。实测 200k 记录/20 段：`search --inverted` 约 0.64s、`query --contains` 约 0.68s、字段组合 `--indexed` 约 0.77s（预热后约 0.61s）、`stats` 约 84ms、`scan` 约 4ms。
- **段数据压缩（列式）**：`compress` 默认按列压缩已 roll 段（`columnar`，也可显式 `rle`/`lzss`），把行流拆成删除位图、offset 增量、时间戳增量、key 字典+索引、value 长度和 value 正文六列，各列独立 LZSS；`stats` 报告实际磁盘占用（跟随冷层链接）。行流的固定 33 字节头与重复 key 几乎全部消失，查询侧把列还原成标准行记录，scan/query/verify/fsck 无需改动。实测 200k 记录 / 18 段（17.99MB）：LZSS 后 5.28MB（3.4x），列式后 1.87MB（9.6x，-89.6%），压缩耗时 0.67s；全量扫描 2.84s（LZSS 2.82s / 未压缩 2.84s），`search --limit -1` 0.54s（LZSS 0.49s / 未压缩 0.45s），`query --indexed` 预热后 0.05s（LZSS 0.04s）。列式帧解析失败或未变小时自动回退 LZSS，压缩变小的段才替换原文件。
- **生命周期 TTL**：`<dir>/TTL` 支持 `default`/`service`/`level`/`prefix` 规则（项目/级别可差异化保留天数，多条命中取更严格者）；`ttl-expire` 与 `maintain`/`serve` 自动执行：整段过期的段直接回收，混合段按段本地压实——存活记录压紧到该段 base 起的连续 offset，过期记录真正从磁盘消失，后续段 offset 不受影响；`next_offset` 经 MANIFEST 持久化并由 append 缺口检测续写，不会复用已删 offset；仍被 consumer guard 保护的段不改写。重写会清理消费者日志游标与 `DEDUP`（下次按内嵌 `__uid=` 重建），但保留 `CURSOR.ingest-*` 等源文件位置游标，自动维护不会因此重放整个源文件。仅 `default` 规则时用段级 `min_ts`/`max_ts` 先判定整段，只有边界混合段逐条重写。每次清理写 `TTL_AUDIT`（JSONL，含 `segments_dropped`/`segments_rewritten`/`offsets_renumbered`/`cursors_cleared`/`records_expired`/策略原文与 `prev` CRC 链，超阈值自动轮转为 `TTL_AUDIT.N`），`ttl-audit` 可按时间窗查询并 `--verify` 校验整条链。ingest 的源文件位置游标（`CURSOR.ingest-*` 及带 tail 的自定义游标）不参与日志 consumer guard，不会把已过期旧段误判为“未读”而保留。
- **副本与高可用**：`replicate --follow` 增量镜像；`HA_STATE` 记录角色，`ha-failover`/`ha-watch`/`ha-rebalance` 支持自动切换与恢复。节点探活不只看目录存在：MANIFEST 不可解码或最新段缺失即判不可读，`ha-failover` 会拒绝不可读的 replica，`ha-status` 同时报告 `exists`/`readable`/`role`/`lag`。`ha-watch` 默认在 N 次失败探测后原子切换 active symlink，并继续监督旧节点；旧节点恢复健康后自动 `ha-rebalance`（`--no-rebalance` 可保持切换后退出；重启的 watcher 会接续返回阶段），读写始终走 active 链接。正向同步拒绝以 primary 为目标，并且除 offset 差外还比较公共前缀内容摘要：等 offset 但内容不同的分叉副本不会被静默覆盖；`ha-rebalance` 以新 primary 为准并报告 `content_diverged`。`--other-replicas` 在切换时标记其余副本 standby 并报告 lag。
- **热温冷分层与归档**：`tier` 将段原地列式压缩（温）或迁入冷目录并以 symlink 占位（冷）；冷目录按源库 FNV-1a 64 命名空间隔离，多个库可共用一个冷 bucket/mount 而不会因同名 `0000000000000000.log` 互相覆盖。查询、verify、fsck、backup、prune 都通过 symlink 透明跨层，`stats` 按 symlink 统计 hot/warm/cold，`tier --dry-run` 只统计仍在热路径的段；`tier-policy` 持久化后 `maintain`/`serve` 自动降冷。`archive` 把包含冷段内容、sidecar 与审计的整目录打成 MLAR 单文件（CRC 校验），可直接 PUT 到对象存储，`--list`/`--extract` 校验内容。

### 检索（4.x）

- **`scan` 族**：offset 区间、key 前缀、key 半开区间、时间区间。
- **`search`**：key/value 子串、`--wildcard`（`*`/`?`）、`--ignore-case`、`--inverted` 词级倒排；CJK unigram 与带空格短语现在也走倒排——先对各 token 的前缀 posting 求交集，再用原始子串精炼，既命中中文/英文关键词又不会把“数 据”误判成“数据”。活跃段每次在内存重建索引且不落盘，roll 段侧车按数据文件 mtime 失效重建，追加后的新记录不会被旧 sidecar 漏掉；回退扫描只扫当前段，不再重复输出摘要。
- **`query`**：`--level`/`--service`/`--host`/`--trace-id`/`--contains`/`--where` AND 组合 + 时间窗 + `--limit`/`--json`；`--level-min`/`--level-max` 范围过滤；时间界经段级 `min_ts`/`max_ts` 下推，`--indexed` 将全部等值/范围条件展开为字段 posting 并**求交集**，候选集本身就是组合结果，`--explain` 可审计下推条件、候选数与跳段数。
- **强制时间窗**：`query`/`search`/`scan` 族/`export-jsonl`/`aggregate`/`cluster`/`trend` 无时间范围时降级为最近 24h（`MOONLOG_QUERY_WINDOW_MS` 可调）；只给 `--until` 时窗口改为结束于该时刻（不再出现 inverted-window 报错或静默 0 结果）；`--require-time` 下必须给 `--since` 或 `--until`，`--since 0` 显式全表。
- **`context`**：按 `--trace-id`/`--thread-id`（均支持 `auto`）/`--service` 关联同请求上下文，支持 `--sort-by-time`。auto 提取失败时明确报错，不再静默退化为“前后 N 条无关联日志”；`--before`/`--after` 负数、以及 TTL/compaction 留下的空洞 offset 都会被拒绝。跨段扫描按 offset 连续输出，`--sort-by-time` 按事件时间稳定排序（同时间保持 offset 顺序），命中锚点始终包含在内。
- **`follow`**：live tail（200ms 轮询可调），支持游标续读、`--commit`、`--json`、`--match`/`--level-min`/`--service` 过滤，SIGTERM 输出终态统计。默认每批输出后 flush，因此端到端延迟按轮询间隔（默认 200ms）有界，重定向到管道/文件也不会卡在 stdio 块缓冲里；`--flush` 进一步逐条刷新，`--no-flush` 关闭批次刷新以换取吞吐。
- **查询保护**：`QueryGuard` 四重防线——执行超时、扫描预算、结果上限、快照读 + `QLOCK` 并发槽；扫描不阻塞写入。扫描预算按记录粒度熔断（单条超大记录当场中止，不必等 512 条采样）；`MOONLOG_MAX_RESULTS` 非法/负数、`--limit < -1` 都会报错而不是静默移除结果上限，并发槽设为 0 时查询立即拒绝（不再空等锁超时）。

### 分析与告警（5.x）

- **`aggregate`**：key/value/kind/时间/键前缀/字段多维聚合 + `--quantile`（p50/p95/p99）。分组字段与分位字段在同一次 logfmt 原地扫描中提取（只复制命中的值，JSON/引号值自动回退完整解析），纯整数毫秒样本走无分配快路径——10 万条 KV 记录的 `--kv-field ... --quantile ...` 约 0.6s。
- **`trend`/`dashboard`**：UTC 分桶直方图（`--bucket`/`--unit` 同义）；桶键用整数 epoch 起点计数、输出时才格式化标签，10 万条记录的分桶约 0.1s。值班面板含错误率、延迟分位数、维度切换（service/level/host/key）、峰值标注与可直接复制的 `--since/--until` 下钻；级别经统一 schema 归一（`severity_number`/`PRIORITY` 与单词级别合并为同一维度），`--service` 按服务值严格匹配（不把 `checkout-api` 与 `checkout_api` 合并），空窗口有明确提示。
- **`cluster`**：数字/十六进制/引号串/`key=value` 归一为模板后聚类，裸 UUID 与 `Object@hash` 也归一，同一错误不会因每次请求的 trace/request id 分成多簇；`--stacks` 识别 Java/.NET/Node/Python/Go/Rust/PHP/Ruby 堆栈帧，Python 的异常尾行（`ValueError: ...`）与 Go 的无地址帧（`main.main()`）归入同一堆栈而不是新开簇；JSON message/level 感知，`--min-count` 过滤长尾。
- **`anomalies`**：零规则自动检测 VOLUME_SPIKE / NEW_PATTERN / SEASONAL_DEVIATION / PATTERN_SPIKE（时长归一）。基线分钟分布包含无记录的分钟（稀疏或完全恒定的基线也能识别同模板突增，std=0 时以 Poisson `sqrt(mean)` 为尺度），`--service` 按服务值严格匹配。
- **`alert`/`baseline`/`watch`**：阈值告警、z-score 基线、滑动窗口持续监控（firing/resolved 去抖、`--metric-stat avg|max|p95`、`--buffer-max`）。空窗口的 p95 返回 0 而不是让进程崩溃；时间戳超前 1 分钟以上的记录会被丢弃并计入 `future_dropped`，坏时钟不会让窗口永久复燃告警；`alert` 的负阈值会直接报错而不是给每个匹配窗口发一遍。
- **通知分发**：stdout / `--notify-file` / `--webhook` / `--dingtalk` / `--wecom` / `--email`+`--smtp-url`；`--snooze-until` 抑制、`--escalate-sec` 升级、`--re-alert-sec` 持续重提醒；curl `-f` 真实判定 HTTP 失败，`--notify-dry-run` 零真实投递；钉钉/企微还会校验响应体 `errcode`（HTTP 200 + 业务错误不再算送达），首次投递失败按 5s 间隔最多重试 3 次（摘要里的 `retries`），`notify-file` 用 O_APPEND 原子追加，邮件 `.eml` 临时文件发送后清理。

### 运维与治理（6.x）

- **RBAC 与多租户**：`<dir>/RBAC`（`role`/`token`/`allow`/`scope`）控制命令级与数据级访问；scope 覆盖写、单键读、范围查询与分析过滤，整库/维护操作要求 unscoped；HTTP 按 Bearer scope 逐 key 预检（越权 403）。scope 前缀带边界：裸 `proj-a` 不会匹配 `proj-ab/...` 或 `proj-a-public`（显式 `/`、`:`、`-`、`_`、`.` 结尾保留原前缀语义）；空 token、空 scope、含空白/换行的 `name`/`token`/`allow`/`scope` 以及重复角色名/token 都会被拒绝，配置失误不会变成全库权限。无 RBAC 文件时保持开放。
- **配额**：`<dir>/QUOTA` 四维（write-bytes/storage-bytes/query-concurrent/retain-days），租户=RBAC 角色。写入量使用固定 1 小时窗口并持久化到 `QUOTA_STATE`（重启不重置，额度判断用剩余量而非累加，超大数不会溢出绕过）；存储量按 key 所属 scope 记账，压缩/过期后自动刷新；query-concurrent 是全局槽之下的租户子配额；retain-days 合入 TTL 的 prefix 规则（仅 QUOTA 也能生效）。超限在 CLI 明确报错、HTTP 返回 429 + Retry-After；角色名含文件名特殊字符时账本与槽文件用原名哈希隔离，不会与相似名串账。
- **操作审计**：`AUDIT` JSONL 留痕（ts/actor/action/decision/target）覆盖查询、导出、删除、配置变更与服务启动（`http`/`serve`），越权/配额拒绝记 deny；`audit` 支持查询、`--verify`、`--rotate`；每行 `prev` CRC32 链式完整性，删行/改行可被抓出，轮转文件也按其 `.head` 尾部锚点校验；`--verify` 在坏行、断链或锚点不符时退出码为 1，可直接用于脚本巡检；达到阈值自动轮转。
- **自监控**：`selfmon` 独立巡检磁盘水位、写入积压、采集延迟、采集停滞、查询失败率，输出 `STATUS=ok|warn|crit`、`--exit-code 0|1|2`、`--json` 全字段。测量不到（磁盘 stat 失败、writer 锁占用、损坏的 writer 快照）统一并入 `warn` 而不是假 `ok`；崩溃残留（陈旧快照且 `pending>0`）即使低于积压阈值也告警；计数/时长阈值 `<=0` 自动回退默认，避免永久告警或静默关闭失败率窗口；阈值可用 `SELFMON/thresholds` 持久化。
- **备份与恢复**：`backup`/`restore` 全量携带段、sidecar、MANIFEST、RBAC/TTL/QUOTA/PARTITION/SCHEMA/TIER/MASK/META、`SELFMON/thresholds`、审计文件与 `BATCHES`，支持增量（配置/审计随源删除同步收敛）；`restore` 有完整性门禁（缺段/大小不符/manifest 未列段/目标非空均拒绝）且恢复校验失败时退出 1；`drill` 一键演练逐条对账全部记录（不再只抽查首尾）并字节对账配置/索引 sidecar/审计链/幂等账本，失败时 `status=fail` 且退出 1。
- **归档导出与合规删除**：`export-jsonl` 支持结构化过滤导出（`text|base64`，`--json` 机读报告）；text 模式对非法 UTF-8 字节转义为 `\u00XX`，输出始终可被 JSON 解析器读取（`base64` 无损），大导出流式写临时文件并在成功后原子替换；`purge` 先流式导出留存副本（可解析 JSONL），再 tombstone → compact → 验证 0 残留，验证失败退出 1。prefix 带边界：`proj-a` 不会误删 `proj-ab/...` 或 `proj-a-public`（显式 `/`、`:`、`-`、`_`、`.` 结尾保留纯前缀语义）；全库空 prefix 需 `--all`。
- **维护工具**：`fsck`（fast 段级 CRC / 全量解码，`--fix` 隔离 `.corrupt` 并截断 torn tail）、`maintain`、`serve`、`merge`/`prune-*`/`compact*`/`recover`、`stats`/`partitions`、`tier-policy`/`schema-policy`。
- **工程化**：property/fuzz 随机截断与损坏恢复测试、`moon bench` 基准、GitHub Actions CI（工具链、`fmt --check`、`.mbti` 快照、bench 阈值四重门禁）。

## 包结构

| 包 | 职责 |
| --- | --- |
| `src/core` | 记录编解码（含 CRC32）、`Record` / `RecordKind`、解析/规范化/采样/脱敏 |
| `src/io` | 存储抽象：`LogWriter` / `LogReader` / `LogTruncate` 与 `IoError` |
| `src/segment` | 单段 append、稀疏索引、范围扫描、恢复、倒排索引 |
| `src/log` | 多段管理、tombstone、保留策略、消费游标、KV 视图、compaction |
| `src/backend_mem` | 内存后端（wasm/js 可用） |
| `src/backend_native` | native 文件后端（C stub FFI、flock、备份/恢复/修复） |
| `src/cli` | 命令行前端（native 可执行） |

## 构建与测试

```bash
moon build --target native   # 构建（含 CLI）
moon test                    # wasm 目标测试
moon test --target native    # native 目标测试
moon bench --target native   # 基准：追加 / 点查 / 范围扫描 / 恢复
moon test --enable-coverage --target native   # native 覆盖率采集
moon coverage report -f summary               # 覆盖率摘要
```

> 仓库禁用 `derive`，且裸 `moon build` 只构建 wasm（`preferred_target = "wasm"`）；改 CLI 后需 `moon build --target native`。

## CLI 用法

构建后可执行位于 `_build/native/debug/build/src/cli/cli.exe`。所有命令的第一个参数为日志目录，无参运行打印完整帮助：

```
moonlog <command> <dir> [args...]
moonlog version | --version
```

**写入与读取**

```
put <dir> <key> <value> [--ts ms] [--idempotent] [--dedup-id id] [--partition day|hour]
put-if <dir> <key> <expected|-> <value>
put-batch <dir> [--batch-id id] <k> <v>...
delete <dir> <key>
get <dir> <offset>            getkey <dir> <key>         getkey-live <dir> <key>
has-key <dir> <key>           get-many <dir> <key>...
scan <dir> [from] [to]        scan-prefix <dir> <prefix>
scan-range <dir> <lo> [hi]    scan-time <dir> <lo> <hi>
```

**采集与接入**

```
ingest <dir> <file> [--format lines|kv|json|template] [--follow|--once|--fifo]
       [--template ...] [--schema] [--min-level ...] [--sample-rate 0-100]
       [--include ...] [--exclude ...] [--mask] [--meta ...] [--dedup-field ...]
       [--cursor-name ...] [--from bytes] [--batch N] [--interval ms]
http <dir> [--format ...] [--port N] [--batch N] [--queue N] [--queue-bytes N] [--backlog-alert N]
parse-check <file> [--format ...] [--template ...] [--schema] [--expect name[=value]] [--json]
bench-write <dir> <count> [--batch N] [--sync never|always|batch] [--warmup N] [--target-qps N]
```

**检索与分析**

```
search <dir> <text> [--inverted] [--wildcard] [--ignore-case] [--field key|value|both]
       [--since ts] [--until ts] [--limit N] [--json]
query <dir> [--level ...] [--level-min ...] [--level-max ...] [--service ...] [--host ...]
      [--trace-id ...] [--contains ...] [--where name=value] [--indexed] [--explain]
      [--since ts] [--until ts] [--require-time] [--sort-by-time] [--limit N] [--json]
context <dir> <offset> <before> <after> [--trace-id ...|auto] [--thread-id ...|auto]
        [--service ...] [--sort-by-time]
tail <dir> <n> [--json]            follow <dir> [start|-|tail] [--once] [--commit] ...
aggregate <dir> [--by key|value|kind|time|prefix] [--kv-field ...] [--quantile ...]
          [--top N] [--json]
trend <dir> [--unit minute|hour|day] [--json]
cluster <dir> [--stacks] [--min-count N] [--json]
dashboard <dir> [--last sec|--since ts --until ts] [--by service|level|host|key]
anomalies <dir> [--since ts --until ts] [--service ...] [--json]
alert <dir> ...        baseline <dir> ...        watch <dir> <match-text> [--threshold N] ...
```

**治理与运维**

```
rbac <dir> init <token> | add <name> <token> <allow> [scope=<prefix>]
          | list | remove <name> | check <command> [key]
quota <dir> [--json] [--recalc]
audit <dir> [--actor ...] [--action ...] [--verify] [--rotate --keep N] [--json]
ttl-expire <dir> [--dry-run] [--json]
ttl-audit <dir> [--since ts] [--until ts] [--limit N] [--json] [--verify]
selfmon <dir> [--json] [--exit-code]             fsck <dir> [fast] [--fix]
maintain <dir> <max-segments> [ttl]              serve <dir> ...
merge <dir> <max-segments>                       compact <dir>
prune <dir> <keep-segments>                      prune-bytes <dir> <bytes>
prune-before <dir> <ts>                          prune-expired <dir> <ttl>
prune-superseded <dir>                           recover <dir>
compress <dir> [columnar|rle|lzss]                 stats <dir> [--json]
partitions <dir> [--unit day|hour] [--json]
partition-policy <dir> [day|hour|off]            schema-policy <dir> [on|off] [--json]
tier <dir> <cold-dir> [--warm N] [--dry-run]     tier-policy <dir> [--warm N]
archive <dir> <file> [--list] [--extract --into <dir>]
backup <src> <dst>                               restore <src> <dst>
drill <dir> [--keep]                             replicate <src> <dst> [--follow]
ha-failover <primary> <replica> [--active <link>]
ha-status <primary> [replica] [--json]           ha-rebalance <old> <new> [--json]
ha-watch <primary> <replica> --active <link> ...
export <dir> <file>                              export-jsonl <dir> <file> [--prefix ...] [--json]
import <dir> <file>                              purge <dir> <prefix> [--into <file>] [--all] [--json]
cursor <dir> <start|-> <limit>                   cursor-commit <dir> <position>
cursor-lag <dir>                                 cursor-save <dir> <name> <pos>
cursor-load <dir> <name>                         cursor-list <dir>
cursor-drop <dir> <name>
```

**示例**

```bash
D=./data
moonlog put $D user:1 alice
moonlog put $D user:2 bob --idempotent
moonlog scan $D
moonlog query $D --level error --since 0 --json
moonlog follow $D tail --level-min warn
moonlog aggregate $D --by key
moonlog dashboard $D --last 3600
moonlog backup $D ./bak && moonlog drill $D
```

## API 概览

| 类型 / 函数 | 包 | 用途 |
| --- | --- | --- |
| `Log::new` / `Log::recover` | `log` | 建立多段日志 / 从已有段恢复 |
| `Log::append` / `append_batch` / `append_batch_atomic` / `Log::delete` | `log` | 追加单条 / 批量 / 原子批量 / tombstone |
| `Log::get` / `scan` / `scan_range` / `scan_reverse` / `scan_time_range` / `tail` / `for_each` | `log` | 点查 / 全扫 / offset 与时间区间 / 最近 N 条 / 流式遍历 |
| `Log::retain_last` / `retain_max_bytes` / `retain_before` / `drop_before` | `log` | 段级保留策略 |
| `Log::build_key_index` / `get_latest` / `get_latest_at` / `get_latest_bloom` / `get_many` / `scan_prefix` / `scan_key_range` / `snapshot` / `compact` | `log` | KV 逻辑视图与 compaction |
| `Log::export_bytes` / `import_bytes` | `log` | 记录流导出 / 回放 |
| `ConsumerCursor::new` / `poll` / `seek` | `log` | 按批消费、提交与回退读位置 |
| `SyncPolicy` / `Log::flush` | `log` | `Never` / `Always` / `Batch` 与显式 fsync |
| `Log::verify` / `VerifyReport` / `Log::segment_summaries` | `log` | 全日志校验 / 逐段统计 |
| `Segment` / `SparseIndex` | `segment` | 单段读写、稀疏索引、崩溃恢复 |
| `MemLog` | `backend_mem` | 内存后端（wasm / js 可用） |
| `NativeFileLog` / `open_log_dir` / `DirLock` | `backend_native` | 文件后端、打开快路径、目录锁 |
| `backup_log_dir` / `restore_log_dir` / `repair_log_dir` | `backend_native` | 物理备份与增量 / 恢复 / 修复 |
| `rle_compress` / `lz_compress` / `columnar_compress` / `crc32` / `Record` | `core` | 行流与列式压缩、校验与记录编解码 |
| `LogWriter` / `LogReader` / `LogTruncate` / `IoError` | `io` | 存储抽象 |

## 在 wasm / JS 中使用

内存后端不依赖 native FFI，可直接在 wasm/js 目标构建运行（`moon test` 即在该目标下执行）：

```moonbit
let store = @backend_mem.MemLog::new()
let log : @log.Log[@backend_mem.MemLog, @backend_mem.MemLog] = @log.Log::new(
  1_048_576,
  base => @segment.Segment::new(store, store, base),
)
ignore(log.append(b"user:1", b"alice", 0))
let recs = log.scan()
```

需要真实文件持久化时改用 `backend_native`（仅 native 目标），接口一致，业务代码无需改动。

## 可运行示例

```bash
moon run examples/mem_demo --target native      # 追加、tombstone、live 视图、消费游标
moon run examples/mem_demo --target wasm        # 同一示例跑在 wasm
moon run examples/native_demo --target native   # 真实文件：打开目录、追加/删除、key 区间、段统计
```

## 架构

```
          ┌──────────────┐
          │  cli（CLI）  │  put / scan / compact / export / fsck …
          └──────┬───────┘
                 │
          ┌──────▼───────┐
          │     log      │  Log[W,R]：多段、offset、保留、游标、KV 视图
          └───┬──────┬───┘
              │      │
    ┌─────────▼─┐  ┌─▼──────────┐
    │  segment  │  │    core    │  记录编解码 / CRC32
    └─────┬─────┘  └────────────┘
          │
   ┌──────▼───────────────────┐
   │ io：LogWriter/Reader/    │
   │     LogTruncate/IoError  │
   └───┬──────────────────┬───┘
       │                  │
┌──────▼──────┐    ┌──────▼────────┐
│ backend_mem │    │ backend_native│  flock / C stub FFI
└─────────────┘    └───────────────┘
```

`io` 抽象让同一份 `log`/`segment` 逻辑同时运行在内存（wasm/js）与文件（native）后端之上；`segment` 负责单段 append、稀疏索引、范围扫描与崩溃恢复，`log` 在其上实现多段管理、全局 offset、保留策略、消费游标、KV 视图与 compaction。

## 磁盘格式

每条记录（小端）：

```
u32 body_len
body:
  u8  flags        (0 = Put, 1 = Delete)
  u64 offset
  i64 timestamp
  u32 key_len
  u32 value_len
  key[key_len]
  value[value_len]
u32 crc32          (仅覆盖 body)
```

段文件名零填充以保证字典序与数值序一致，例如 `0000000000000007.log`。

段与目录的持久化元数据：

- `<name>.log.index`：段计数、稀疏索引快照、key Bloom 过滤器、时间跨度、已 roll 段的 data CRC32/压缩标志/原始大小；格式 v1→v7 递增演进，高版本含 `ts_sorted` 与压缩算法字段。
- `<name>.log.keys`：段内 key → 最新 offset（含 tombstone 标志），含 CRC32，缺失或损坏时回退重建。
- `MANIFEST`：`roll_size`、`next_offset` 与段清单（`base_offset`、`byte_size`），打开时校验段文件真实大小。
- `.inv`：倒排/字段列 sidecar；缺失、损坏或版本不符时自动删除并懒重建。
- `LOCK`：`flock` 目录锁载体；`CURSOR`/`CURSOR.<name>`：`u32 magic("MLCU") + u64 position + u32 crc32`。
- 元数据以原子替换落盘（tmp → fsync → rename → fsync 目录），任意时刻崩溃只会留下旧版或新版。

## 运维要点

- **fd 上限**：每个打开段占 1 个 fd，段数接近 `ulimit -n` 时打开/写入会失败；用 `merge`/`maintain` 合并段，或持久化 `SELFMON/thresholds` 做预警。
- **维护周期**：定期 `maintain <dir> <max-segments> [ttl]`——合并段控制读放大与 fd 占用，回收冗余与过期数据，压缩已 roll 段并构建索引 sidecar。
- **游标语义**：`prune-*` 自动跳过仍含未消费记录的段；`compact`/`compact-expired`/`import` 会重排 offset，执行后需用 `cursor-commit 0` 重置游标；`merge` 保留 offset，游标继续有效。
- **fsck 两档**：日常用 `fsck <dir> fast`（段级 CRC，不解码记录体），事故用 `fsck <dir>`（全量解码，定位记录级损坏），`--fix` 隔离/截断并重建元数据。
- **异地同步**：段文件不可变，是天然增量复制单元——`backup <dir> primary-bak` 后 `rsync -a --delete primary-bak/ 远端:`，备机结构与主目录一致，可直接读或 failover 接管。

开发里程碑与逐轮复核记录见 `git log`（M0–M216）。

## 许可

Apache-2.0