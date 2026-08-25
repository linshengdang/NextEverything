# Requirement

## Product Goal

发布 NextEveryThing 1.0.3，使大目录初始扫描可稳定完成、重启后不创建新 generation 重头写入；新增文件由 FSEvents 自动进入索引；应用可登录自启；查询优先显示首批结果并持续更新。

## Users

- Home 索引长期停留在“正在索引 danglinsheng”的现有用户。
- 希望应用常驻并自动发现新文件的用户。
- 在百万级索引上希望输入后立即看到部分结果的用户。

## Functional Requirements

1. Config/VERSION 更新为 1.0.3。
2. 若 root_state 已为 scanning，自动恢复必须返回原 scan_generation；只有手动“重新索引”才强制新 generation。
3. 同 generation 且字段无变化的 upsert 必须不执行 UPDATE，减少重复 WAL、FTS 和 FSEvents。
4. 需要全扫的启动从当前 FSEvent ID 监听；只有 ready 启动才从旧 checkpoint 回放离线变更。
5. 当前 SQLite 数据库所在目录必须从 FileScanner 和 EventCoalescer 中排除，避免索引数据库自身。
6. 已在进行的扫描不得被普通重复请求取消重启；手动重建仍可明确强制重启。
7. 新建/删除/重命名文件及目录继续在 350 ms debounce 后增量 upsert/delete，并在成功后保存 checkpoint。
8. 设置页增加“登录时自动启动”checkbox，使用 macOS 13+ SMAppService.mainApp；首次签名 app 启动默认尝试注册，用户可以关闭。
9. SQLite 提供基于 rowid keyset 的 SearchPage。AppModel 首批请求 40 条，后续每页 100 条，持续追加至 500 条或无更多结果。
10. 新查询必须中断旧 SQLite page；每页发布前校验 query/generation，不能混入旧结果或重复结果。
11. 查询进行时状态栏优先显示已发布结果数；后台扫描进度不得覆盖搜索反馈。

## Non-Functional Requirements

- 扫描默认 batch 提升至 32,768，保持最多三批有界并行，避免无界内存。
- 100k 数据上宽泛查询首个 40 条 page 目标 <100 ms；选择性 trigram page 目标 <20 ms。
- 现有 43 项测试不回退，并新增 resume/no-op/exclusion/page/cancellation 测试。
- 不修改或停止当前正在运行的旧版本进程和用户数据库；只构建新 app 供用户替换后重启。
- 继续无网络、无内容读取、无第三方依赖。

## Scope

范围内：1.0.3、扫描恢复与事件顺序、数据库排除、自动增量、登录自启、渐进分页搜索、状态文案、测试与 DMG。

范围外：持久 BFS 目录队列、daemon/root helper、内容搜索、Intel/公证。
