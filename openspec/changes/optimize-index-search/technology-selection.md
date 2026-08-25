# Technology Selection

## Decision Summary

- Frontend：保持 SwiftUI + AppKit。
- Backend：无。
- Database：保持系统 SQLite，schema v2 增加 FTS5 trigram external-content 虚表、同步 trigger、generation 和 FSEvents checkpoint。
- Tests：Swift Testing 运行环境下继续使用 XCTest，增加迁移、FTS、取消、generation、事件游标和性能基准。
- Build：Swift Package Manager + 现有 shell 打包脚本。
- Deployment：Apple Silicon `.app` 与免安装 DMG，adhoc 签名。

## Frontend

继续使用当前 SwiftUI Table 和 AppModel。首次搜索索引升级通过现有状态栏显示，不加入新的复杂设置页。查询 debounce 从 120 ms 缩短到约 45–60 ms；SQLite 层负责真正取消旧语句。

## Backend

不增加后台服务。扫描、FTS rebuild 和查询继续在应用进程中运行；SQLite actor 是唯一连接拥有者，FSEvents callback 只投递值类型事件。

## Database

选择 SQLite FTS5 `tokenize='trigram'`。虚表只索引 `normalized_path`，因为文件名是完整路径的最后组成部分；查询再 join `items.rowid` 获取展示字段。external-content 结构避免在 FTS 中重复存储原路径文本。

至少一个 term 长度 ≥ 3 时，构造双引号 phrase 的 MATCH 表达式；双引号按 FTS5 规则转义。MATCH 只生成候选，所有 terms 仍通过绑定的 LIKE 复核。短词保留 v1 SQL 回退。

schema v2 在 `items` 增加 `scan_generation INTEGER NOT NULL DEFAULT 0`，在 `root_state` 增加同名 generation。全扫 upsert 只在 `normalized_path` 真正变化时触发 FTS update trigger，减少重复 token 写入。`idx_items_root` 保留用于根清理，移除不能帮助 `%term%` 的 `idx_items_name`。

数据库为空的首次 generation scan 暂停逐行 FTS trigger，枚举完成后执行一次 bulk `rebuild` 再恢复 trigger；这把 100 万条 release 合成写入从逐条 token 路径的约 58.87 秒降到约 38.15 秒。已有索引的后续 generation scan 不清空 FTS，未变化路径也不会重复生成 token。

SQLite 增加约 64 MiB cache、256 MiB mmap 上限、memory temp store 和更大的 WAL autocheckpoint。仍使用 WAL + synchronous NORMAL，保持掉电安全与吞吐的平衡。

## Testing

- schema v1 fixture 迁移：行数/根状态保持、v2 列存在、FTS rebuild 可重入。
- FTS 语义：AND、folding、特殊字符、name/path、排序和 limit 与旧行为一致。
- generation：begin 不清空、完成删除 stale、中断保留、旧 generation 不能错误完成。
- event model：event ID 被携带、rename 不触发全根、dropped 等仍触发。
- cancellation：取消长查询返回 CancellationError，后续查询仍可用。
- 性能：100k 预热 trigram 查询和批量 upsert；可选 1m release 基准打印耗时。

## Build and Deployment

使用 `DEVELOPER_DIR=/Applications/开发工具/WD Discovery/Xcode.app/Contents/Developer xcrun swift test`、`scripts/build-app.sh`、`scripts/build-dmg.sh` 和 `scripts/verify-dist.sh`。DMG 文件名保持 `SwiftFind-0.1.0.dmg`，此次为同版本优化构建。

## Architecture

```text
FileScanner (4096 batch, generation)
       │
       ▼
SQLiteIndexStore actor ── items ── FTS5 trigram external-content
       │                    ▲              │
       │                    └── triggers ──┘
       ▼
AppModel search generation + SQLite interrupt

FSEvents(since durable ID) → EventCoalescer
  ├─ normal/create/remove/rename → path/subtree calibration
  └─ dropped/wrapped/root change → generation full scan
```

## Rejected Options

- 继续纯 `%LIKE%`：B-tree 无法用于前置通配符，实测 116 万行需要 2.25–3.57 秒并临时排序。
- 每次启动全量扫描：正确但对百万文件产生持续 I/O，启动后长时间处于 busy。
- 自建 trigram 关系表：可控但每个 token 一行，代码、空间和批量维护成本高于 SQLite FTS5。
- Spotlight：速度快，但索引范围、遗漏和隐私行为由系统控制，无法满足现有明确根目录模型。
- 每个 rename 全根重建：过于保守，下载/构建目录的常规 rename 会反复触发百万级扫描。
- unigram/bigram 全索引：显著增加空间和写放大；短查询先保留回退。

## Upgrade Path

如果真实 FTS 索引体积过大，可改为 contentless-delete 表或只索引相对路径。若 1–2 字符成为常用瓶颈，可加可选 bigram 辅助索引。多个外接卷的历史事件可靠性需要提升时，把单个 host event checkpoint 扩展为按设备/卷保存游标。
