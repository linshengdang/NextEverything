# Requirement

## Product Goal

发布 NextEveryThing 1.0.4，使超过 100 万文件的索引在长时间扫描期间仍可快速查询，搜索读取不被后台写入阻塞，目录事件不再触发全表删除扫描，并能在应用退出后从持久目录队列继续。

## Users

- Home 内有 100 万以上文件且首次索引持续较久的用户。
- 当前 FTS 因未完成扫描而关闭、查询需要数秒的升级用户。
- 需要应用常驻并持续增量更新，同时要求搜索保持响应的用户。

## Functional Requirements

1. `Config/VERSION` 更新到 1.0.4，DMG名同步。
2. schema 更新到 v4，新增持久 `scan_queue` 和 `(root_path, scan_generation)` 清理索引，兼容 v1-v3 数据。
3. `beginReplacement` 只有在空数据库且无有效搜索索引时才能延迟 FTS；已有有效 FTS 不得因 replacement 关闭。
4. 当 FTS 未准备且已有至少 100,000 条记录时，启动恢复或扫描批次必须重建并启用 FTS，不等待全量扫描完成。
5. AppModel 必须为磁盘数据库创建独立搜索连接；所有UI查询走搜索连接，写连接只负责索引生命周期和事件校准。
6. 写连接完成 FTS rebuild 后必须刷新搜索连接 readiness，后续页面使用 trigram。
7. `removePathAndDescendants` 使用 exact + 二进制 path range，并由现有 path 主键执行。
8. 全量 replacement 使用目录级持久队列：初始化、claim、complete/enqueue、processing恢复和完成清理。
9. 队列扫描默认使用最多4个worker；worker只并发枚举目录，批量写入仍由单一写actor串行。
10. 崩溃或取消后，done目录不得再次claim；processing目录在恢复时重置为pending。
11. package和符号链接目录仍作为结果记录，但不得入队递归；数据库排除目录不得记录或入队。
12. 正则查询保守提取固定三字符以上片段生成FTS候选，再以完整正则复核；无法提取时保持正确的全表回退。
13. 搜索页面继续首批40、续页100、最多500，并保持取消、generation校验和去重。
14. 扫描完成后执行轻量优化和WAL checkpoint；不得自动执行阻塞性的 VACUUM。

## Non-Functional Requirements

- 100万条合成索引中，三个字符以上宽泛/选择性FTS查询首批40条目标均小于100 ms。
- 100万条不存在FTS关键词不得退化为items全表LIKE扫描。
- 100万条不存在子树的删除目标小于100 ms，并验证查询计划使用path主键范围。
- 队列恢复测试必须证明至少一个done目录在第二次运行中未重新处理。
- 双连接测试必须证明搜索可在写连接事务期间读取上一个WAL快照，而不是等待写任务完成。
- 保持无网络、无内容读取、无第三方依赖，控制内存和并发。
- 不运行或安装开发产物，不修改当前用户数据库；只构建替换包。

## Scope

范围内：1.0.4、schema v4、扫描期FTS、双连接、范围删除、持久目录队列、4 worker扫描、regex预过滤、测试、文档和DMG。

范围外：多库分片、后台特权服务、内容搜索、绝对一分钟冷扫描承诺、公证和Intel包。
