# Discovery

## Inferred Requirements

- 启动不能因为旧 FSEvents 回放而立刻取消并重启正在进行的全量扫描。
- 同一未完成 root 必须复用现有 scan_generation；重复经过的同 generation 路径不再次写盘。
- 数据库目录必须同时从全量扫描和 FSEvents 增量计划中排除。
- 应用启动并完成初始扫描后，新增、删除、重命名应在短延迟内自动更新。
- 支持“登录时自动启动”设置；首次从已签名 app bundle 启动默认尝试开启。
- 搜索第一小页应尽快出现，后续页持续追加，输入变化可立即取消旧分页。

## Missing Decisions

- 用户未指定首批/总结果数：默认首批 40，后续每页 100，总上限 500。
- 用户未指定自动启动默认值：本次明确提出自动运行，默认尝试开启，并提供 checkbox 关闭。
- 是否实现完整目录队列断点：1.0.3 先复用 generation + 无变化 upsert no-op，避免 schema/扫描器大改；持久目录队列留作后续。

## Recommended Defaults

- 需要全扫时从当前 FSEvent ID 建立监听，避免回放已由全扫覆盖的历史事件。
- 无需全扫时才从持久 checkpoint 回放离线期间变更。
- 扫描批次从 16,384 提升为 32,768，并保持最多三批有界流水线。
- 渐进搜索使用 rowid keyset，而不是 OFFSET 或全局排序；结果按发现顺序稳定追加。
- 普通一次性 `search` 保留用于已有排名测试和兼容。

## Must-Have

- 根因修复、扫描/事件排除、resume generation、no-op upsert 测试。
- FSEvents 新文件/删除/重命名测试保持通过并新增 excluded path 测试。
- SMAppService 登录自启开关和失败提示。
- SQLite SearchPage + AppModel 渐进追加、取消和去重。
- 版本 1.0.3、全量测试和 DMG。

## Nice-to-Have

- 状态栏在搜索期间显示“已显示 N 条，继续查找”，后台扫描不覆盖搜索反馈。
- 设置页显示登录项需要系统批准的状态。

## Out of Scope

- 后台 daemon、root 权限、绕过 TCC。
- 持久化每个待扫描目录的完整 BFS 队列。
- 搜索内容、网络同步、外部搜索服务。

## Questions for User

无需阻塞问题；自动启动与分页参数采用上述默认值。
