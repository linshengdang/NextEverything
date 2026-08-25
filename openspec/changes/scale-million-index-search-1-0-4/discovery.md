# Discovery

## Inferred Requirements

- SQLite 继续作为单一索引数据库；使用 WAL 下的独立读、写连接，而不是按目录拆多个数据库。
- 只要已有足够记录，扫描未完成也必须构建并启用 FTS；已有有效 FTS 的 replacement 不得为了速度关闭它。
- 当前从旧版遗留的 `fts_updates_enabled=0` 且有大量记录的数据库，在恢复扫描前先重建一次 FTS。
- 子树删除必须通过 `path` 主键的二进制范围完成，不能用前置 LIKE 扫描全表。
- 全量扫描需要持久化目录级 work queue；进程中断后只重做 processing 目录，不从 Home 根重新枚举。
- 使用有限的目录枚举并发，默认 4 worker，SQLite 仍保持一个写者。
- 正则若包含至少一个连续三字符固定片段，先生成 trigram FTS 候选；无法安全提取时才分块全表扫描。
- 搜索读连接的 FTS readiness 必须在写连接完成 rebuild 后立即刷新。

## Missing Decisions

- FTS 提前启用阈值：采用 100,000 条，与现有基准规模一致。
- worker 数量：默认 4，允许内部根据处理器数限制为 2...4。
- 持久队列恢复粒度：按目录，而不是尝试保存不稳定的 `DirectoryEnumerator` 游标。
- 是否增加普通 name/path 索引：不增加；只增加 `(root_path, scan_generation)` 这一清理用复合索引。
- 对复杂 regex 的完整语法分析：1.0.4 采用保守固定字面提取，遇到转义、字符类或分支不确定时可少优化但不能漏结果。

## Recommended Defaults

- 写连接沿用 FULLMUTEX/WAL；搜索连接采用独立 `SQLiteIndexStore` 实例并只承担读取。
- FTS rebuild 完成后显式让搜索连接重新读取 metadata 状态。
- 队列表使用 `(root_path, scan_generation, directory_path)` 主键和 state 索引；启动恢复时将 processing 重置为 pending。
- 每个目录先写入该目录和直接子项，再原子加入子目录并标记当前目录 done；崩溃最多重做当前目录，no-op upsert 保证低成本。
- 目录范围上界使用 `normalizedPath + "0"`，因为所有后代以 `normalizedPath + "/"` 开头且 `/` 的二进制排序小于 `0`。

## Must-Have

- 版本 1.0.4。
- 扫描期 FTS 可用和旧 `fts_updates_enabled=0` 恢复路径。
- AppModel 使用独立搜索连接，查询不在写 actor 后排队。
- 子树范围删除及查询计划/边界测试。
- schema v4 持久目录队列、恢复和有限并发扫描。
- regex 固定片段 FTS 预过滤且无漏结果。
- 既有测试不回退，新增双连接、FTS阈值、queue resume、range、regex测试。
- Release构建、严格OpenSpec校验和绿色DMG。

## Nice-to-Have

- 扫描完成后执行轻量 `PRAGMA optimize` 和 WAL checkpoint，不自动执行耗时 VACUUM。
- 设置或状态栏区分“正在恢复目录队列”和“正在构建快速查询索引”。

## Out of Scope

- 多数据库分片、外部搜索服务、Spotlight替换。
- root helper、daemon、文件内容索引。
- 任意正则都保证毫秒级；没有固定字面的 regex 和 1～2 字符子串仍采用可取消分块扫描。
- 对首次遍历 100 万路径作绝对一分钟承诺；文件系统遍历本身存在硬下限。
- 公证、Intel通用包。

## Questions for User

用户已同意按上述百万级优化方案升级，无需阻塞问题。
