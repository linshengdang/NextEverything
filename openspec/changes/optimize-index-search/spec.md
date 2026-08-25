# Spec

## Behavior Requirements

### Requirement: Existing databases upgrade without losing indexed items

#### Scenario: Open schema v1
- **WHEN** 应用打开包含既有 `items`、`root_state` 和 schema version 1 的数据库
- **THEN** 应用原地增加 generation/FTS 所需结构并标记为 schema version 2，不删除 items、根状态或用户目录配置

#### Scenario: Interrupted search-index build
- **WHEN** FTS rebuild 尚未标记 ready 就中断并再次启动
- **THEN** 应用重新执行幂等 rebuild，成功后才持久化 ready 版本

### Requirement: Trigram candidates accelerate compatible substring queries

#### Scenario: Three-or-more-character term
- **WHEN** 查询至少有一个规范化后长度 ≥ 3 的词
- **THEN** SQL 查询先使用 `items_fts MATCH` 得到 rowid 候选，再对候选应用所有原始 LIKE 条件和原排名

#### Scenario: Broad short query
- **WHEN** 所有规范化词都短于 3 个字符
- **THEN** 查询回退到兼容的 LIKE 路径并返回与旧版相同语义的结果

#### Scenario: Literal special characters and folding
- **WHEN** 输入包含大小写差异、变音符号、全半角差异或 `%`、`_`、`\`
- **THEN** 最终结果与 v1 规范化及 LIKE 字面量规则一致，FTS 只影响候选集而不放宽或收窄语义

### Requirement: Superseded searches stop promptly

#### Scenario: User continues typing
- **WHEN** 上一个 SQLite 搜索尚未完成而 queryText 再次变化
- **THEN** 应用取消旧任务并中断对应 SQLite 语句，只有最新 generation 可以发布结果

### Requirement: Completed roots are reused at startup

#### Scenario: Normal relaunch
- **WHEN** 配置根在 `root_state` 中为 ready 且数据库搜索索引已 ready
- **THEN** 应用立即显示已有计数和可搜索结果，不调用该根的全量 scanner

#### Scenario: Missing or interrupted root
- **WHEN** 配置根没有 root_state，或状态不是 ready
- **THEN** 应用在后台重建该根

### Requirement: File-system changes resume from a durable checkpoint

#### Scenario: Relaunch after offline changes
- **WHEN** 存在最后成功处理的 FSEvent ID
- **THEN** 新 stream 从该 ID 启动并把历史变化送入同一个 coalescer/calibration 流程

#### Scenario: First v2 launch without checkpoint
- **WHEN** 既有 ready 索引没有事件 ID
- **THEN** 应用记录当前系统 event ID 并从该时刻开始监听，不强制丢弃并重建整个现有索引

### Requirement: Routine renames remain incremental

#### Scenario: Rename event
- **WHEN** FSEvents 报告 item-renamed 路径且没有 dropped/wrapped/must-scan/root-changed 标志
- **THEN** coalescer 将其作为 changed path 校准；存在的新路径被 upsert/子树扫描，不存在的旧路径及后代被删除

#### Scenario: Event stream cannot guarantee completeness
- **WHEN** 报告 dropped、wrapped、must-scan-subdirs 或 root-changed
- **THEN** 对受影响根安排安全全量 generation scan

### Requirement: Full reconciliation preserves searchable data

#### Scenario: Scan begins
- **WHEN** 根开始一次 replacement
- **THEN** store 增加该根 generation 并标记 scanning，但不预先删除旧 items

#### Scenario: Scan batches arrive
- **WHEN** scanner 提交当前 generation 的 items
- **THEN** 新记录插入，已有记录更新元数据和 generation；路径未变化时不重复写 FTS tokens

#### Scenario: Scan completes
- **WHEN** 当前 generation 枚举成功结束
- **THEN** store 删除该根 generation 不同的 stale items，再原子标记 ready

#### Scenario: Scan is cancelled
- **WHEN** 扫描取消或失败
- **THEN** 旧 items 保留、root 保持非 ready，下一次启动或重试能够继续安全校准

### Requirement: Scanner reduces hot-path overhead

#### Scenario: Large directory scan
- **WHEN** scanner 枚举大量 URL
- **THEN** 根路径只规范化一次，枚举 URL 使用已知规范路径构造 IndexedItem，并默认以 4096 条一批提交事务

## Error Handling

- SQLite 不支持 schema version > 2 时拒绝打开并显示版本错误，不尝试降级。
- FTS5/trigram 创建失败时报告搜索索引不可用，不删除原数据。
- FTS rebuild 或 scan 失败时不写 ready 标志；用户可重新启动或手动重新索引。
- SQLite interrupt 对被取消查询转换为 `CancellationError`，不显示数据库损坏警告。
- 历史 FSEvents 出现可靠性标志时全量校准，不静默推进成已同步状态。
