# Design

## Architecture

优化不改变进程边界。`AppModel` 负责编排启动、搜索 generation、扫描 task 和 FSEvents checkpoint；`SQLiteIndexStore` actor 独占连接并实现 schema v2、FTS、generation reconcile 与可取消查询；`FileScanner` 在 detached task 中枚举并以 4096 条批量提交。

## Module Boundaries

- `SearchQuery.swift`
  - 提供 `trigramTerms` 与安全的 FTS5 phrase expression；LIKE pattern 保持不变。
- `SQLiteIndexStore.swift`
  - v1→v2 DDL、FTS external-content 表与 triggers。
  - `prepareSearchIndex`/ready 状态。
  - generation begin/upsert/finish、roots needing scan、event ID metadata。
  - FTS 快速查询、短词回退和 cancellation interrupt。
- `IndexedItem.swift`
  - scanner 专用构造路径，跳过每条记录的重复 lexical/root normalization。
- `FileScanner.swift`
  - 默认 4096 batch，继续负责资源键、package/symlink 边界、取消和错误计数。
- `FileSystemWatcher.swift`
  - 接受 `sinceWhen`，callback 保留每条 event ID，暴露当前 host event ID。
- `EventCoalescer.swift`
  - rename 从 full-scan 标志集合移除；真正不可靠的 stream 标志不变。
- `AppModel.swift`
  - 首次启动 prepare FTS；加载/初始化 checkpoint；只扫描缺失/非 ready 根；扫描传递 generation；事件处理后推进 checkpoint。
- `SwiftFindCoreTests`
  - 扩展 store/query/event/scanner 覆盖和性能输出。

## Data Flow

### Schema migration and FTS preparation

1. store 初始化读取 metadata schema version。
2. v1 增加 `scan_generation` 列；新库直接创建 v2 结构。
3. 创建单列 `items_fts` 和 insert/delete/path-change triggers，设置 schema version 2。
4. AppModel 窗口出现后的 startup task 调用 `prepareSearchIndex`。
5. 若 `search_index_version` 未 ready，执行 external-content `rebuild`；成功后才写 ready metadata。

### Search

1. `queryText` 变化取消旧 task，约 50 ms debounce。
2. store search 先检查 cancellation。
3. 有 trigram term 时，用 quoted phrases 组成 MATCH AND 表达式：`items_fts JOIN items ON rowid`。
4. 所有 term 的 `(normalized_name LIKE ? OR normalized_path LIKE ?)` 继续作为最终过滤。
5. 原 CASE 排名和稳定次序继续在候选集上执行。
6. task cancellation handler 从任意线程安全调用 `sqlite3_interrupt`；SQLITE_INTERRUPT 映射为 CancellationError。

### Generation reconciliation

1. `beginReplacement(root)` 在事务中把 root generation +1 并标记 scanning，返回 token，不删除 items。
2. 若数据库为空，store 暂停 FTS triggers 并清除 ready 标志；scanner batch 用 token 快速写 items。
3. 非空数据库的冲突行更新元数据与 generation；FTS trigger 仅在 normalized path 真变化时运行。
4. `finishReplacement(root, token)` 先确认 token 仍是当前 generation，再删除 generation 不同的行并标记 ready；若处于首次 bulk 模式，随后一次性 rebuild FTS 并恢复 triggers。
5. 取消时不 finish，因此旧行仍可搜且 root 会在下次启动进入 needs-scan；未 ready 的 FTS 也会在启动时恢复构建。

### Durable FSEvents

1. startup 读取 metadata 的 `last_fsevent_id`；没有时取 `FSEventsGetCurrentEventId` 并保存。
2. watcher 使用该 ID 创建 historical stream。
3. callback 把 path、flags、event ID 投递给 AppModel。
4. coalesced plan 成功应用后保存 batch 最大 ID；保存函数只接受比当前更大的值。
5. rename 进入 changed-path 校准；stream dropped/wrapped/root-change/must-scan 进入 generation full scan。

## Key Decisions

- **只 FTS 索引 normalized path**：等价覆盖 name 命中，避免重复 name token。
- **FTS 后仍 LIKE**：把 tokenizer 仅作为无假阴性的候选器，业务语义集中在旧过滤条件。
- **migration DDL 与大 rebuild 分离**：init 快速完成，窗口可先显示；ready metadata 让 rebuild 可恢复。
- **generation 而非 delete-first**：减少删除/重插 FTS 写放大，也让搜索在重建中持续可用。
- **事件游标存 metadata TEXT**：避免 UInt64 event ID 与 SQLite signed INTEGER 的边界问题。
- **短查询兼容回退**：trigram 天生不能加速 <3 字符，不用高空间 unigram/bigram 改变整体权衡。

## Risks and Mitigations

- **首次 FTS rebuild 占用时间/磁盘**：只运行一次、UI 显示状态、external-content 不重复存原文、失败不删除 items。
- **系统 SQLite 缺 trigram tokenizer**：目标 macOS 13+ 自带满足需求的 FTS5；创建失败清晰报错且原表保持。
- **MATCH tokenizer 与 LIKE 语义差异**：只选择长度 ≥3 term，并由 LIKE 最终复核；特殊字符和 Unicode 有回归测试。
- **rename 只报告一侧造成 stale 行**：FileEvents 通常给出旧/新路径，事件路径存在性校准两类；明确可靠性丢失时全扫，手动重建仍可最终校准。
- **取消时 sqlite3_interrupt 竞态**：operation 开始前检查 Task cancellation；SQLite 文档保证 interrupt 可跨线程调用，语句结束后连接可复用。
- **旧 app 与新 app 同时打开数据库**：WAL/busy timeout 防止损坏；不主动迁移或关闭用户当前运行进程，分发验证使用测试数据库。
