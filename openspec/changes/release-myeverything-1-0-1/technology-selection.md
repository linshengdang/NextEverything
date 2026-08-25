# Technology Selection

## Decision Summary

- Frontend：SwiftUI，设置页改为 preset/dynamic IndexLocation checkbox 列表。
- Backend：无。
- Database：SQLite schema v3，FTS5 trigram `detail=none, columnsize=0`，自定义 ICU REGEXP scalar function。
- Scanner：Foundation DirectoryEnumerator path-only 快速模式，16,384 batch。
- Tests：XCTest + opt-in current-Mac release benchmark。
- Build：SwiftPM + shell，`Config/VERSION` 单版本源。
- Deployment：`MyEverything-1.0.1.dmg`，arm64 ad-hoc。

## Frontend

保留主窗口 Table。搜索框帮助文字增加 `*.pdf` 和 `regex:`。SettingsView 不再以 NSOpenPanel 为主要入口，而是遍历 `IndexLocationCatalog`，用 Toggle 展示选择状态；被父 root 覆盖的位置禁用并解释。旧 custom root 被合入 catalog，确保升级可见。

## Backend

仍为单进程。`AppModel` 处理 checkbox、legacy storage path、扫描 bulk session 和 regex 输入错误。FSEvents 结构不变。

## Database

FTS5 detail-none 不存 token position/column-size，显著减少百万路径索引的构建时间和空间。因为 detail-none 不支持大于 3 字符 token 的 phrase 查询，SearchQuery 把每个必需固定 fragment 展开为去重三字符窗口，例如 `report` → `rep AND epo AND por AND ort`；最终 LIKE 保证实际连续、顺序和 glob 语义。

Glob 转为绑定 LIKE pattern：`*`→`%`，`?`→`_`，原 `%`/`_`/`\` 继续转义。普通 term 自动加前后 `%`。regex 使用 `sqlite3_create_function_v2` 注册 `regexp_ci(pattern, value)`；全局线程安全缓存复用 `NSRegularExpression`，SQL 对 name/path 执行。regex 不做不安全的文字提取，所以默认可取消全表扫描。

schema v2→v3 仅重建 FTS 虚表和 triggers，items/root_state/checkpoint 保持。`search_index_version` 仅在 rebuild 成功后更新。

## Testing

- SearchQuery：literal、glob、escaped glob、`?`、regex prefix、invalid regex、trigram windows。
- SQLite：glob/regex 行为、detail-none 查询、migration v2→v3、取消后连接复用。
- Locations：标准目录、卷、legacy root、覆盖/最小根、旧 defaults migration。
- Scanner：path-only 的 directory flag、metadata nil、package/symlink 边界、16,384 batch。
- Branding/version：脚本与 plist 验证 MyEverything/1.0.1，无发行级 SwiftFind 残留（legacy migration 常量除外）。
- Performance：100k/1m synthetic 与当前 roots release cold benchmark。

## Build and Deployment

`Config/VERSION` 只含语义版本。build-app/build-dmg/verify-dist 默认读取它，也允许 CI 环境显式覆盖。target/executable/app/icon/DMG/volume 均为 MyEverything；Core target 暂留 `SwiftFindCore`，因为它是内部模块且重命名不会带来用户收益。

## Architecture

```text
IndexLocationCatalog ── checkboxes ── AppModel roots
                                    ├─ FSEvents
                                    └─ FileScanner(path-only, 16K batches)
                                                 │
                                                 ▼
SQLite items + generation ── one bulk rebuild ── FTS5 detail-none trigrams

SearchQuery
  ├─ literal/glob → required trigrams → FTS candidates → bound LIKE verify
  └─ regex:       → regexp_ci(name/path), cancellable fallback
```

## Rejected Options

- 把 glob 当完整 regex：`*.pdf` 在标准 regex 中非法，不符合用户直觉。
- 自动猜测任意 regex：普通文件名括号/方括号会意外改变语义。
- 每文件读取 size/date：在百万文件下 stat I/O 是冷扫描主要瓶颈之一。
- Spotlight 作为唯一数据源：无法保证用户选择根的完整性与一致增量语义。
- unigram/bigram FTS：空间/构建写放大过高；短查询保留回退。
- 复制 0.7–1GB legacy DB：浪费升级时间和磁盘；原位复用更安全。
- 重命名 Core 中所有 SwiftFind 类型：高 churn、无可见收益。

## Upgrade Path

若 path-only Foundation 枚举仍超过目标，再以 `getattrlistbulk` 替换 scanner 实现，不改变 store/onBatch 接口。未来可将 regex 必需字面量分析限制在无 alternation 的安全子集以启用 FTS。元数据列可在空闲时后台 hydrate。
