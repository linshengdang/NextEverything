# Requirement

## Product Goal

让 SwiftFind 在约 100 万至 200 万个文件/目录记录下仍能快速启动、增量维护并即时按文件名或路径搜索，避免普通重启、重命名和手动重建造成不必要的全库删除与全根扫描。

## Users

- 在 MacBook 上管理大型个人目录、源码、下载文件或外接磁盘的用户。
- 希望使用免安装、离线、本机文件名索引工具，并愿意用一定磁盘空间换取即时子串搜索的用户。

## Functional Requirements

1. 应用必须无损打开现有 schema v1 索引，并迁移到 schema v2。
2. schema v2 必须维护一个与 `items` 同步的 trigram 搜索索引；迁移中断后，下次启动必须可以重新构建，而不是要求删除数据库。
3. 对包含至少一个长度 ≥ 3 的规范化词的查询，必须先用 trigram 索引缩小候选集，再用原 LIKE 条件验证完整语义。
4. 搜索必须继续支持多词 AND、名称或路径命中、case/diacritic/width folding、`%`/`_`/`\` 字面量以及既有排序和 500 条上限。
5. 新查询必须取消正在执行的旧查询，过时结果不能覆盖较新的输入。
6. 已完成的根必须在普通重启时直接复用；只有未建立、上次中断或收到明确全量校准标志的根才自动全扫。
7. 应用必须持久化最后成功处理的 FSEvent ID，并在再次启动时从该游标续接变化。
8. 正常 create/modify/remove/rename 事件必须做路径或子树级校准；rename 本身不得固定触发整个根重建。
9. 手动或安全退化的全量校准必须使用 generation 标记。旧记录在扫描中保持可搜，完成时只删除本轮未见记录。
10. 扫描热路径必须减少重复路径规范化，并使用更大的事务批次；扫描进度和取消能力继续可用。

## Non-Functional Requirements

- 在 Apple Silicon 本机、100 万条合成记录、预热后，常用 ≥3 字符的选择性查询目标 < 100 ms；不得再出现全表扫描查询计划。
- 100,000 条内存数据库批量写入/更新性能测试必须在合理测试环境内完成，且 generation 重扫不能重复写入 FTS 内容。
- 搜索结果语义回归测试、schema 迁移测试、generation 中断/完成测试、FSEvents 游标测试必须自动化。
- 首次 FTS 构建期间 UI 保持响应并显示明确状态；后续启动不重复构建。
- 所有数据仍仅存本机，不读取文件内容，不新增网络、登录项、LaunchAgent 或管理员权限。
- 代码保持 Swift concurrency 边界清晰；SQLite 连接仍由 actor 串行拥有。

## Scope

范围内：SQLite schema v2、FTS5 trigram、查询取消、generation 扫描、FSEvents 游标续接、事件策略、扫描批次和热路径、测试、OpenSpec 复核及 DMG 重打包。

范围外：文件内容索引、Spotlight 依赖、1–2 字符专用 n-gram 表、新查询语法、Intel 构建、公证和严格零残留模式。
