# NextEveryThing 开发流程与核心功能手册

> 当前基线：NextEveryThing 1.0.8（2026-09-01）
> 适用范围：需求分析、OpenSpec 规划、索引与查询开发、结果勾选与文件导出、性能调优、测试和绿色 DMG 发布。

## 1. 产品定位

NextEveryThing 是受 Windows Everything 启发的 macOS 原生文件名搜索工具。它只索引文件和目录的路径、名称及少量元数据，不读取文件内容，不联网，不上传数据，也不安装后台服务。

主要目标：

- 百万级文件名索引仍可快速返回首批结果。
- 索引写入、实时文件变化和查询可以并行工作。
- 支持字面量、通配符、AND 联合条件和真正正则表达式。
- 查询结果可以继续在本地二次筛选，并保留有限的会话历史。
- 搜索结果中的普通文件可以独立勾选，并安全扁平导出到同一目录且不覆盖已有项目。
- 并发、SQLite 缓存、结果数和历史数都有硬上限。
- 以原生 arm64、ad-hoc 签名的绿色 DMG 分发。

不属于本项目的能力：

- 文件内容全文检索。
- OR、NOT、括号和通用布尔查询语言。
- 云同步、远程搜索或路径上传。
- 为每个目录建立独立数据库分片。

## 2. 技术栈与总体架构

| 层 | 技术与职责 |
|---|---|
| UI | SwiftUI，主查询、结果表、结果内筛选、文件复选框、三态全选、导出控件、历史侧栏、设置页、进度与 ETA |
| 应用状态 | `AppModel`，协调查询 generation、索引任务、历史、筛选、独立行聚焦/勾选、导出和 FSEvents |
| 核心库 | `SwiftFindCore`，路径模型、查询解析、SQLite、扫描器、分区协调器和纯 Foundation `FileExporter` |
| 数据库 | SQLite WAL、FTS5 trigram、一个 writer、最多三个 read-only reader |
| 文件变化 | macOS FSEvents，合并事件后做增量校准或安排完整扫描 |
| 构建 | SwiftPM、shell 打包脚本、ad-hoc codesign、UDZO DMG |
| 规格 | 项目内 discovery-driven OpenSpec 工作流 |

核心数据流：

```text
索引目录选择
  -> RootSet 去重并移除嵌套根
  -> 持久 scan_queue
  -> 最多 4 个目录扫描 worker
  -> SQLite writer 批量 upsert
  -> 10 万条阈值或扫描结束时准备 FTS5

主查询输入
  -> SearchQuery 解析/校验
  -> PartitionSearchEngine 按独立根分区
  -> 最多 3 个 read-only SQLite reader
  -> 每个分区 40/100 条键集分页
  -> 先完成的页面立即发布
  -> 最多保留 500 条去重结果
  -> 最多 8 个临时历史快照

结果内筛选
  -> IndexedItemMatcher 预编译 glob/regex
  -> 只遍历当前 live/历史页的最多 500 条
  -> 不访问 SQLite、不创建持久快照

导出勾选文件
  -> AppModel 按当前显示顺序快照 checked IDs
  -> 选择一个目标目录
  -> FileExporter 校验源路径、类型和符号链接边界
  -> 在目标卷临时复制一次
  -> 按原名、 (1)、 (2) 顺序原子排他发布
  -> 汇总成功、重名改名、目录跳过和失败数量
```

## 3. 核心功能

### 3.1 索引目录

- 设置页提供整台 Mac、个人目录、桌面、文稿、下载、Workspace、媒体目录和挂载磁盘选择。
- `RootSet.minimal` 会移除重复或被父目录覆盖的子目录，避免重复索引。
- 多个互不包含的根目录是独立查询分区，可并发查询。
- 父目录与子目录不能同时作为独立分区；要让 Workspace 单独并发，需要取消它的父目录并选择其他同级目录。
- 数据库路径按 NextEveryThing、MyEverything、SwiftFind 的顺序兼容旧版本。

### 3.2 完整索引与断点恢复

- `root_state` 记录每个根的 `ready/scanning` 状态和 generation。
- `scan_queue` 持久保存目录级任务，退出后可以继续同一 generation。
- 最多 4 个 worker 并行枚举目录。
- 项目批次最多 32,768 条，目录完成批次最多 512 个。
- package 不深入遍历，符号链接目录不跟随，数据库自身目录被排除。
- replacement 完成时删除旧 generation 的记录。
- ready 根还必须存在 `path == root_path`、目录类型为真的根项目标记；缺失时自动重新索引。这一规则防止旧根清理后永久显示 0 条。

### 3.3 增量索引

- FSEvents 监听配置根目录。
- 事件先短暂合并，父路径会压缩子路径，排除数据库自身事件。
- 普通新增、修改、删除或重命名执行路径级校准。
- 必须重新扫描的事件进入完整根扫描；扫描中到来的变化会安排 follow-up 扫描。
- FSEvent checkpoint 只前进，不倒退，并在完整扫描安全完成后保存。

### 3.4 SQLite 与 FTS

主要表：

| 表 | 用途 |
|---|---|
| `items` | 路径、根、名称、父路径、归一化字段、目录标志、大小、时间、generation |
| `items_fts` | `normalized_path` 的 FTS5 trigram 外部内容索引 |
| `root_state` | 根扫描状态和 generation |
| `scan_queue` | 持久目录扫描队列 |
| `metadata` | schema、FTS 状态、FSEvent checkpoint 等 |

关键索引与策略：

- `path` 是主键，路径删除使用有边界的主键范围。
- `idx_items_root_generation(root_path, scan_generation)` 服务 replacement。
- 窄 `idx_items_root(root_path)` 利用 SQLite 自动附加的 rowid，让根范围键集分页避免 `TEMP B-TREE`。
- WAL 允许 writer 提交期间 reader 读取已提交快照。
- writer 页缓存目标 64 MiB、mmap 上限 256 MiB。
- 每个 read-only reader 页缓存目标 8 MiB、mmap 上限 64 MiB，三个 reader 的显式页缓存目标合计不超过 24 MiB。
- FTS 未准备好时保证 LIKE/regex 正确性；达到 10 万条或扫描结束后建立/重建 FTS。

### 3.5 查询语法

普通输入按名称或完整路径匹配。多个有效词使用 AND：

```text
annual report
\*.pdf 基础架构
```

明确连接词也表示 AND，并且不会作为文件名关键词：

```text
\*.pdf AND 基础架构
\*.pdf && 基础架构
\*.pdf 并且 基础架构
\*.pdf 并且包含 基础架构
```

连接词只在独立成词且位于两个条件之间时移除。文件名中的 `research-and-design.pdf` 不会被改写。

通配符支持 `*` 和 `?`，同时兼容用户输入的反斜杠形式：

```text
*.pdf
\*.pdf
*invoice*
report-?.pdf
基础架构\*.pdf
```

真正正则必须使用 `regex:`：

```text
regex:^report-[0-9]+\.pdf$
regex:^基础架构.*\.pdf$
```

查询执行规则：

- 大小写、变音符号、全半角折叠后比较。
- 普通词、glob 中固定片段和安全正则字面量优先生成 trigram FTS 候选。
- FTS 只是候选过滤，最终仍用 LIKE 或完整 regex 复核，不能漏结果。
- 带分支、字符类或无法安全提取字面量的正则回退到完整正则扫描。
- 无效正则在 UI 直接显示错误，不执行查询。

### 3.6 分区并发与渐进结果

- 配置的独立根是查询分区，仍使用同一个 SQLite WAL 文件。
- 最多三个明确的 reader slot；同一 reader actor 不会被两个子任务同时使用。
- 首轮每个分区最多 40 条，后续轮次最多 100 条。
- 快分区完成后立即发布，不等待慢分区。
- 每轮结束后保持根之间的公平性，避免单个大根垄断 500 条上限。
- 合并时按路径去重，总结果最多 500 条。
- query generation 和 parsed query 双重校验，旧任务不能污染新输入。
- SQLite cancellation 使用 operation ID 和 `sqlite3_interrupt`，取消后连接仍可继续使用。
- 状态栏显示分区数、页面数、结果数、耗时、进度和近似 ETA。

### 3.7 结果内筛选

- live 和历史结果表上方都有二次筛选栏。
- 复用普通词、AND、glob 和 `regex:` 语义。
- `IndexedItemMatcher` 在输入变化时只编译一次表达式。
- 最多遍历当前 500 条值，不触发 SQLite。
- 显示“筛选后数量/原始数量”，支持清除、空状态和正则错误。
- Command-F 聚焦结果筛选栏。
- 主查询变化或历史页切换时清空筛选，避免旧条件造成结果消失的错觉。
- 打开、Finder 显示、复制路径和 Table 选择都解析筛选后的可见结果。

### 3.8 临时查询历史

- 仅当前运行会话保存，不写数据库。
- 最多 8 个查询，每个最多 500 条，重复的归一化查询替换旧快照。
- 保存完成、取消和失败状态，以及结果数和耗时。
- 选择历史页不改变主查询、不执行 SQL。
- 当前结果 500 条加历史 4,000 条，最多保留 4,500 个 `IndexedItem` 值。

### 3.9 结果勾选与文件导出

- `selectedID` 只表示单个表格聚焦行；打开、Finder 显示和复制路径仍只作用于该行。
- `checkedIDs` 独立保存待导出的当前可见普通文件；目录复选框禁用。
- 三态全选只针对当前筛选后的可见普通文件，并且是点击时的快照；后续渐进结果不自动勾选。
- 主查询或历史上下文变化时清空聚焦和勾选；筛选与结果更新会移除不再可见的 ID。
- 所有文件直接导出到目标目录，只保留最后一级名称，不创建源目录树。
- 重名按原名、` (1)`、` (2)` 递增；普通名称在最后一个扩展名前插入后缀，例如 `archive.tar.gz -> archive.tar (1).gz`。
- 点文件按无扩展名处理，例如 `.env -> .env (1)`。
- 已有文件、目录和符号链接都视为名称占用，不覆盖、不删除，并继续尝试下一个后缀。
- 最终发布使用 `RENAME_EXCL`；单项失败不终止批量导出。
- 源符号链接、符号链接源父目录、越出声明索引根的路径和不支持的文件类型均被拒绝。
- 缺失源文件进入失败报告，并沿用现有索引校准流程。

### 3.10 自动运行与文件操作

- 使用 `SMAppService.mainApp` 管理登录时自动启动。
- 支持打开文件、在 Finder 中显示、复制完整路径。
- 操作前检查路径是否存在；不存在时给出提示并校准索引。
- 受保护目录依赖 macOS 完全磁盘访问权限，应用不自行提权。

## 4. 代码导航

| 文件 | 职责 |
|---|---|
| `Sources/NextEveryThing/AppModel.swift` | 主状态机、搜索/扫描任务、筛选、历史、FSEvents、独立聚焦/勾选、导出协调与完成报告 |
| `Sources/NextEveryThing/ContentView.swift` | 主窗口、搜索头、历史页、状态栏 |
| `Sources/NextEveryThing/SearchResultsView.swift` | 二次筛选栏、结果 Table、文件复选框、三态全选、勾选数量、导出控件与上下文操作 |
| `Sources/NextEveryThing/SearchHistorySidebar.swift` | 临时查询导航和管理 |
| `Sources/NextEveryThing/SettingsView.swift` | 索引根与登录项设置 |
| `Sources/SwiftFindCore/SQLiteIndexStore.swift` | schema、写入、replacement、队列、分页搜索、取消 |
| `Sources/SwiftFindCore/FileScanner.swift` | 普通与持久队列扫描 |
| `Sources/SwiftFindCore/FileSystemWatcher.swift` | FSEvents 封装 |
| `Sources/SwiftFindCore/EventCoalescer.swift` | 文件事件压缩与计划 |
| `Sources/SwiftFindCore/SearchQuery.swift` | 连接词、glob、regex、LIKE、FTS 表达式 |
| `Sources/SwiftFindCore/IndexedItemMatcher.swift` | 当前结果的预编译本地匹配 |
| `Sources/SwiftFindCore/PartitionSearchEngine.swift` | 三路分区分页、渐进更新、进度与 ETA |
| `Sources/SwiftFindCore/SearchHistory.swift` | 有界会话历史模型 |
| `Sources/SwiftFindCore/RootPreferences.swift` | 根集合最小化和偏好保存 |
| `Sources/SwiftFindCore/FileExporter.swift` | 扁平导出、源安全校验、目标名称分配和原子排他发布 |
| `Tests/SwiftFindCoreTests/FileExporterTests.swift` | 扁平路径、冲突后缀、不覆盖、链接边界和并发导出回归 |
| `Config/VERSION` | 唯一发布版本源 |
| `scripts/build-app.sh` | release app、Info.plist、图标和 codesign |
| `scripts/build-dmg.sh` | 绿色 DMG 打包 |
| `scripts/verify-dist.sh` | bundle、签名、架构和只读挂载验证 |

## 5. Discovery-first OpenSpec 开发流程

每个有用户可见行为或架构变化的版本都使用独立 change：

```text
Idea
-> Discovery
-> Requirement
-> Technology Selection
-> Spec
-> Design
-> Acceptance
-> Tasks
-> Implementation
-> Test
-> Review
-> DMG
```

### 5.1 创建 change

名称建议包含功能和目标版本：

```bash
openspec new change <change-name>-1-0-x --schema discovery-driven
openspec status --change <change-name>-1-0-x --json
```

### 5.2 生成规划产物

严格按依赖顺序生成：

```bash
openspec instructions idea --change <change> --json
openspec instructions discovery --change <change> --json
openspec instructions requirement --change <change> --json
openspec instructions technology-selection --change <change> --json
openspec instructions spec --change <change> --json
openspec instructions design --change <change> --json
openspec instructions acceptance --change <change> --json
openspec instructions tasks --change <change> --json
```

规划阶段不能先改应用代码。低风险缺省值可以记录在 Discovery，不必反复阻塞用户。

### 5.3 实施前检查

```bash
openspec change validate <change> --strict --json
openspec instructions apply --change <change> --json
```

必须完整读取 apply 输出的每个 `contextFiles`，再开始应用代码。实现时逐项完成 `tasks.md`，不能只在最后笼统勾选。

### 5.4 实施与验证

推荐顺序：

1. 先实现 SwiftFindCore 的纯模型、SQL或协调器。
2. 为核心边界和回归点增加确定性测试。
3. 编译核心层，修复错误后再接 AppModel。
4. 接入 SwiftUI，确保单项文件操作使用当前聚焦行，批量导出只使用独立勾选状态。
5. 跑所有非可选测试和与变化相关的性能诊断。
6. 构建 debug/release。
7. 对照 Acceptance 逐条评审并记录结果。
8. 再次严格校验 OpenSpec，确认任务全部完成。
9. 最后生成、挂载和验证 DMG。

## 6. 测试与性能基线

优先使用完整 Xcode 工具链：

```bash
DEVELOPER_DIR="/path/to/Xcode.app/Contents/Developer" xcrun swift test
swift build
swift build -c release
```

当前仅安装 Command Line Tools 的机器可能出现 `no such module 'XCTest'`。这属于本机工具链问题，不代表应用代码失败；可以使用独立 Swift smoke runner 做等价核心回归，但发布记录必须说明该事实。

可选百万条基准通过环境变量显式启用，避免普通测试每次耗时：

```bash
NEXTEVERYTHING_RUN_MILLION_BENCHMARK=1 <million-benchmark-runner>
```

1.0.8 功能验证基线：

- 扁平输出、顺序后缀、已有内容保留、点文件命名、缺失源继续处理、链接拒绝和并发排他发布通过 focused smoke 验证，连续 20 次运行通过。
- Debug 和 release 构建通过。
- 完整 XCTest 仍需要提供 XCTest 模块的完整 Xcode 工具链。

1.0.6 性能测量基线：

- 74 项非可选核心回归通过，普通 runner 跳过两个明确 opt-in 基准。
- 10 万条首屏约 0.1–0.2 ms 量级。
- 100 万条合成索引 34.516 s，热 trigram 查询 0.487 ms。
- 500 条结果本地筛选 0.402 ms。
- `~/workspace` 历史真实冷建 1,326,839 条为 189.861 s。

合成索引低于 60 秒不等于真实整盘冷建承诺。APFS 遍历、小目录数量、权限检查和 package 数量会主导真实扫描时间。

## 7. 版本与绿色 DMG 发布

版本号唯一来源：

```text
Config/VERSION
```

每次用户可见版本变化都递增末位，例如 `1.0.7 -> 1.0.8`。构建脚本负责同步 bundle short/build version 和 DMG 文件名，不要在多处手工维护版本。

发布命令：

```bash
./scripts/build-dmg.sh
./scripts/verify-dist.sh
stat -f '%N %z bytes' dist/NextEveryThing-<version>.dmg
shasum -a 256 dist/NextEveryThing-<version>.dmg
```

发布检查：

- debug 和 release 均成功且无新增警告。
- 所有非可选测试通过，相关 opt-in 基准通过。
- OpenSpec strict validation 无错误和警告，tasks 全部完成。
- App 名、bundle ID `com.local.nexteverything`、版本、图标正确。
- 可执行文件为 arm64 Mach-O。
- app 通过 `codesign --verify --deep --strict`。
- DMG 只读挂载后包含 `NextEveryThing.app` 和指向 `/Applications` 的链接。
- 手工检查单行聚焦、独立导出勾选、三态全选、扁平输出、顺序后缀和不覆盖已有项目。
- 记录最终字节数和 SHA-256；任何重打包都会改变哈希，必须重新记录。
- 未经公证的 ad-hoc 包只适合本机或受信团队测试。

## 8. 安全边界与常见陷阱

### 8.1 不碰 live 数据

- 开发和验包期间不要启动新构建。
- 不要停止、替换或写入已安装应用正在使用的数据库。
- 诊断 live 库时只使用 read-only SQLite，并限制耗时；结束自己启动的重查询。
- 基准使用内存库或临时目录，不能复用 live 索引。

### 8.2 根目录一致性

- 查询分区使用精确 `root_path = ?`，配置根与记录根不一致会得到 0 条。
- 切换父根到子根后必须完成 replacement，不能只保留旧 `root_path`。
- `root_state=ready` 本身不够，根项目标记是完成不变量。
- 启动顺序是 prune 旧根、审计当前根、再安排 replacement。

### 8.3 查询正确性优先

- FTS 只能缩小候选，不能替代最终 LIKE/regex 复核。
- 不能为了速度从复杂 regex 中提取不安全的“必含”片段。
- 新增查询语法必须同时实现 SQLite 路径和本地结果 matcher 的一致性测试。
- 连接词只能删除明确的独立 token，不能对子串做全局替换。

### 8.4 内存与并发

- reader 上限保持 3，scanner worker 上限保持 4，除非新的基准证明改变更优。
- active 结果上限 500，历史上限 8×500。
- 不为本地筛选保存第二份长期快照。
- 增加 SQLite 索引时评估写入和磁盘成本；增加连接时同时评估 cache/mmap。

## 9. 后续扩展判断

- 需要 OR/NOT 时，应引入查询 AST，并让 SQLite 编译器和本地 matcher 共用它。
- 需要筛选超过 500 条时，应增加明确的“应用到整个索引”动作，而不是悄悄把本地筛选变成数据库查询。
- 只有在根过滤、FTS、键集分页和读连接并发经过真实 profiling 仍不够时，才考虑物理分库。
- 需要文件内容检索时应作为独立产品能力设计，不能塞进当前路径 trigram 索引。
