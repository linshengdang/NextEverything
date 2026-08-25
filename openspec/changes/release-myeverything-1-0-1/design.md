# Design

## Architecture

仍采用 SwiftUI + SwiftFindCore + SQLite actor。新增位置 catalog、版本单源和 legacy resolver；查询层扩展 mode；scanner 改 path-only；store v3 使用 detail-none FTS 和 SQLite regex function。应用 target/发行物改名 MyEverything。

## Module Boundaries

- `Config/VERSION`：默认 semantic version。
- `Package.swift` / `Sources/MyEverything/`：MyEverything executable 与 UI。
- `RootPreferences.swift`：旧 bundle defaults fallback，只迁移一次。
- `IndexLocation.swift`：位置 value type、标准目录/卷发现、selected/covered 状态计算。
- `IndexStorage.swift`：选择 MyEverything 新路径或原位 legacy SwiftFind DB。
- `SearchQuery.swift`：literal/glob/regex 解析、LIKE patterns、regex validation、required trigrams。
- `SQLiteIndexStore.swift`：schema v3、detail-none FTS、regexp_ci、mode-specific SQL、deferred bulk rebuild。
- `IndexedItem.swift`：`makeFast` path-only 构造。
- `FileScanner.swift`：无 resourceValues 的 16K batch 枚举；`read` 继续供增量事件使用。
- `AppModel.swift`：location toggles、legacy storage、query error、multi-root bulk finalization。
- `SettingsView.swift`：checkbox catalog UI。
- `scripts/`：读取 VERSION、MyEverything 命名和验证。

## Data Flow

### Upgrade and identity

1. build script 读取 Config/VERSION，生成 MyEverything.app plist。
2. RootPreferences 先读新标准域；若 key 从未存在，再读取旧 suite 并保存到新域。
3. IndexStorage 检查新 DB；若不存在且 legacy DB 存在，返回 legacy 路径原位使用。
4. store 将 v2 FTS table 重建为 v3 detail-none；items 不动。

### Location toggles

1. catalog 从 home 标准 URL、workspace、mounted volume 和 roots 生成 candidates。
2. Settings Toggle 调用 `setRoot(path, enabled)`。
3. RootSet.minimal 去重；AppModel 删除被父目录替代的旧 root 数据，启动新 root scan，重启 watcher。
4. UI 对 `candidate != selectedRoot && isDescendant(candidate, selectedRoot)` 标记 covered/disabled。

### Query

1. `regex:` → compile validation → regexp_ci on raw name/path → cancellable SQL。
2. 其他输入按空白分 terms；检测 `*`/`?` 后构造 literal 或 glob LIKE pattern。
3. 每个必需 fixed fragment 规范化并滑动生成 3-scalar tokens，去重后 MATCH AND。
4. FTS rowid candidates join items；所有 term 的 bound LIKE 再验证；原排名应用于结果。
5. 无 token 时回退 LIKE scan；新输入 cancellation handler 调 sqlite3_interrupt。

### Fast cold index

1. scanner 对 root 只做一次存在/目录检查。
2. DirectoryEnumerator 不请求 resource keys；package/symlink 边界由 enumeration option 和 URL directory marker处理。
3. `makeFast` 写 path/name/parent/isDirectory、normalized strings，size/time 留 null。
4. 16,384 rows/transaction 写 items；空 DB 时 triggers 保持 disabled。
5. 每个 root finish 只做 generation cleanup，不立即 rebuild。
6. AppModel 检测最后一个 scan task 完成，调用一次 `prepareSearchIndex`。

## Key Decisions

- glob 自动、regex 显式：同时满足用户输入习惯和严格术语。
- 不移动 workspace 根目录：项目身份完全改名而不破坏当前工具工作路径。
- legacy DB 原位复用：最快且避免 GB 级复制；旧目录是兼容实现细节。
- detail-none + three-char AND：减少 FTS build/size，最终 LIKE 消除 unordered trigram 假阳性。
- path-first index：1 分钟目标优先；size/date 不值得阻塞百万文件冷扫描。
- deferred rebuild：多根初扫只能有一次最昂贵的 FTS build。

## Risks and Mitigations

- `URL.hasDirectoryPath` 在枚举 URL 上不可靠：自动测试真实临时目录；若失败仅对目录 entry 采用低成本 type 查询或切换 getattrlistbulk。
- regex full scan 慢：明确 `regex:` 高级模式、可取消；literal/glob 保持 FTS。
- v3 detail-none migration 增加首次启动时间：状态栏显示准备搜索索引，ready 标志可恢复。
- 旧版同时运行并写 legacy DB：WAL/busy timeout；升级文档要求退出旧版。
- 整台 Mac 权限/卷不可预测：catalog 显示路径和权限告警，benchmark 区分 skipped；不声称绕过 TCC。
- 当前真实扫描仍超过 60 秒：profile enumeration/normalization/SQLite/FTS 阶段，只采用不牺牲完整性的下一步优化。
