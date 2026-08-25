# Design

## Architecture

SwiftFind 采用单进程、分层、离线架构：

```text
┌─────────────────────────────────────────────────────┐
│ SwiftFind executable                               │
│  SwiftUI Views ── @MainActor AppModel              │
│                         │                           │
│                         ├── RootPreferences         │
│                         ├── Index orchestration     │
│                         └── FileSystemWatcher       │
├─────────────────────────┼───────────────────────────┤
│ SwiftFindCore           │                           │
│  SearchQuery        FileScanner                     │
│  EventCoalescer     SQLiteIndexStore actor          │
│                         │                           │
└─────────────────────────┼───────────────────────────┘
                          ▼
          Application Support/SwiftFind/index.sqlite3
```

SwiftUI 和系统文件操作留在 executable target；可测试的模型、查询、扫描、事件归并和数据库逻辑放在 `SwiftFindCore` library。应用无网络栈、无服务端、无第三方包。

## Module Boundaries

### Project and distribution

- `Package.swift`：声明 macOS 13 平台、`SwiftFindCore`、`SwiftFind` 与测试 target，链接 SQLite3 和 CoreServices。
- `Config/Info.plist`：应用 bundle 元数据模板。
- `scripts/build-app.sh`：release 编译、bundle 组装、Info.plist 注入、ad-hoc 签名。
- `scripts/build-dmg.sh`：staging、Applications 链接、压缩 DMG。
- `scripts/verify-dist.sh`：bundle、签名、架构与挂载内容验证。

### SwiftFindCore

- `IndexedItem.swift`
  - `IndexedItem`：数据库与 UI 共用的不可变值类型。
  - 路径规范化、显示类型/大小所需基础字段。
- `SearchQuery.swift`
  - 查询 trim、按空白切词、case/diacritic folding。
  - SQLite LIKE 字面量转义。
- `SQLiteIndexStore.swift`
  - 唯一 SQLite connection 的 actor 所有者。
  - schema v1、prepared/bound statements、事务 upsert、按根删除、按路径/后代删除、count、search。
  - `root_state` 标记替换扫描的开始/完成，便于识别未完成扫描。
- `FileScanner.swift`
  - 在 detached utility task 中使用 `FileManager.DirectoryEnumerator`。
  - 读取必要的 resource keys，以 500 条为默认批次回调写入。
  - 返回扫描数量与跳过错误；每批检查 Task cancellation。
- `RootPreferences.swift`
  - 标准化绝对路径、按路径边界判断包含关系、去除重叠根。
  - 用注入的 `UserDefaults` 保存 `[String]`，测试不接触真实偏好设置。
- `FileSystemWatcher.swift`
  - 封装 FSEventStream 生命周期，将原始 flags 映射为 `FileSystemEvent`。
  - 使用 file-level events、watch-root 和 no-defer flags。
- `EventCoalescer.swift`
  - 去重事件路径、消除已有祖先路径下的冗余子路径。
  - 识别 dropped/wrapped/root-changed/must-scan-subdirs flags，决定增量校准或全根重建。

### SwiftFind executable

- `SwiftFindApp.swift`：`@main App`、Window、Settings scene、菜单命令。
- `AppModel.swift`：唯一 `@MainActor ObservableObject`，负责展示状态、搜索 generation、扫描 task、根管理、watcher 重启和 AppKit 文件操作。
- `ContentView.swift`：搜索框、状态栏、空状态、结果 Table 和工具栏。
- `SettingsView.swift`：根目录列表、添加/移除/重建以及隐私说明。
- `SearchResultsView.swift`：表格列、选择、双击和上下文操作。

## Data Flow

### Launch and reconciliation

1. `AppModel` 计算 Application Support 路径并打开 `SQLiteIndexStore`。
2. 从 `RootPreferences` 读取并规范化根目录。
3. 立即用已持久化索引提供搜索，同时启动根目录 FSEvents watcher。
4. 对数据库标记为未完成的根目录执行重建；其余根目录执行启动校准。MVP 可使用后台重建来弥补应用关闭期间未持久化 FSEvent ID 的变化。
5. 状态与总数通过 MainActor 更新到 UI。

### Full indexing

1. 用户添加根或触发重建；`AppModel` 取消同根旧 task。
2. store 将 root state 标记为 scanning 并删除该根旧记录。
3. `FileScanner` 在 utility detached task 中枚举；每批 `await store.upsert(items)`。
4. progress 回调只向 MainActor 发送计数，不传递数据库句柄。
5. 成功后 root state 标记 complete；取消或失败则保持 incomplete，供下次恢复。

### Incremental events

1. FSEvents 在专用串行 queue 产生事件。
2. `AppModel` 将 350 ms 内事件合并，使用 `EventCoalescer` 找到最小路径集合。
3. 事件丢失、根改变或 rename 标志出现时调度对应根的完整重建；FSEvents 的 rename 可能只提供新旧路径中的一端，因此不能只对事件路径做 upsert。
4. 对不存在路径调用 `removePathAndDescendants`；对存在文件 upsert；对存在目录先清理该子树再扫描子树。
5. 刷新 count，并在当前查询非空时重新搜索。

### Search

1. `queryText` 变化时取消上一个 120 ms debounce task，并递增 generation。
2. `SearchQuery` 规范化关键词；空查询立即清空结果。
3. 非空查询调用 actor 的 `search(query, limit: 500)`。
4. SQL 为每个 term 生成 `(normalized_name LIKE ? ESCAPE '\\' OR normalized_path LIKE ? ESCAPE '\\')`，所有值绑定。
5. 结果回到 MainActor 后只有 generation 与当前值仍一致才发布。

### Result actions

1. Table 将选择 ID 保存到 `AppModel.selectedID`。
2. open/reveal/copy 命令解析当前结果。
3. 操作前检查 `fileExists`；失效时异步从 store 删除该路径、展示 warning 并重新搜索。
4. 有效路径交给 `NSWorkspace` 或 `NSPasteboard`，没有删除/移动行为。

## Key Decisions

### SQLite ownership

SQLite connection 不跨 actor 暴露。所有 C statement 在方法结束前 finalize；字符串使用 `SQLITE_TRANSIENT` 语义绑定。数据库初始化运行 schema version 1，并拒绝未知的新版本，防止旧应用破坏未来数据库。

### Path identity and root containment

存储使用标准化绝对路径作为主键，去除非根路径尾部斜杠并解析 `.`/`..`。用户选中的根目录本身解析为 canonical symlink target，避免 macOS 对同一事件混用 `/tmp` 与 `/private/tmp` 等别名；根内遇到的符号链接仍作为项目索引但不跟随遍历，以避免越过用户选择范围。根包含判断使用路径组件边界，不能把 `/Users/a/work` 错当成 `/Users/a/work2` 的祖先。

### Query normalization

Swift 使用固定的 POSIX locale 做 case/diacritic folding，写入和查询走相同函数。`%`、`_`、`\` 在生成 LIKE pattern 前转义，所有输入通过 bind API；不支持用户提供 SQL、glob 或正则。

### Scan correctness versus availability

全量重建采用“清理旧根再分批写入”，实现简单且不会重复，但扫描过程中该根只部分可搜。UI 明确显示 scanning；未来若需要零空窗可加入 generation/staging table 后原子切换。

### FSEvents correctness

FSEvents 可能合并或丢弃事件，因此它是“需要校准的提示”而不是精确操作日志。普通 create/remove/modify file-level event 做子路径校准；任何 rename、dropped、wrapped、root changed、must scan subdirs 标志都退化为全根重建。rename 采用此策略是因为系统不保证同时报告旧路径和新路径。

### Distribution trust

本轮 `codesign -s -` 仅保证 bundle 内部一致性，不建立公开开发者信任。脚本通过环境变量允许后续注入真实签名身份，但永不把证书或 Apple 凭据写入项目。

## Risks and Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| `%term%` 查询无法使用普通 B-tree | 大索引查询变慢 | 限制 500 条、索引/排序字段最小化、性能测试；超过阈值后加 trigram |
| 目录包含数百万项 | 初扫慢、I/O 高 | utility priority、事务批次、进度、取消、用户选择范围 |
| macOS TCC 拒绝部分目录 | 结果不完整 | 不崩溃、记录 warning、设置页解释 Full Disk Access |
| 应用退出期间错过变化 | 持久索引陈旧 | 启动后台校准；未来持久化 FSEvent ID |
| FSEvents 回调桥接生命周期错误 | 崩溃或泄漏 | watcher 独占 callback box 与 stream，stop/deinit 严格 invalidate/release，手工事件验收 |
| 外接盘离线 | 根扫描失败或旧结果失效 | 保留配置、标记不可用、其他根继续工作、用户可重试 |
| 未公证 DMG 被 Gatekeeper 阻止 | 外部用户无法顺畅安装 | README 明示本地试用限制；正式发布流程列出签名/公证步骤 |
| SwiftUI Table 在大量结果时卡顿 | 交互延迟 | 结果硬上限 500、简单 cell、按需系统图标 |
| 通用架构构建在 Command Line Tools 下不可用 | Intel 包缺失 | 默认当前架构可交付；ARCHS 可配置，在 Xcode CI 验证 universal |
