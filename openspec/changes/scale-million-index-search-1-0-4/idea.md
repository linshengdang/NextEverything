# Idea

## Rough Idea

将 NextEveryThing 升级到 1.0.4，面向当前 Mac 上超过 100 万文件的真实规模继续优化。重点不是盲目增加普通索引，而是让扫描期间的搜索可用、后台写入不阻塞查询、目录校准不再全表扫描，并使大扫描能够按目录真正断点续建。

## Initial Goal

在百万级索引上，三个字符以上的普通/通配符查询尽快使用 FTS5 并在 100 ms 内返回首屏；索引写入与查询并行；目录删除使用主键范围；扫描以持久目录队列和有限并发恢复；可提取固定字面的正则先用 FTS 过滤。发布 `NextEveryThing-1.0.4.dmg`。

## Known Constraints

- 当前真实库约 1.12 GB、590,657 条，Home 为 scanning generation 2，`fts_updates_enabled=0`。
- 只读实测 `%pdf%` 首批 41 条约 1.89 s，不存在关键词约 9.81 s。
- 目录子树 LIKE 校准约 3.18 s，查询计划为全索引扫描；运行时采样确认它会占住单一 SQLite actor。
- 现有 `items_fts` 是 FTS5 detail-none trigram；前置 `%` 无法由普通 B-tree 索引优化。
- 保持 macOS 13+、SwiftUI、SQLite/FSEvents、离线和不读取文件内容。
- 不修改、停止或直接迁移当前运行进程及用户数据库；开发只生成替换应用。
- 版本按规则从 1.0.3 升到 1.0.4。
