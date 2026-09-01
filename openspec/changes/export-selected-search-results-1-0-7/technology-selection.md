# Technology Selection

## Decision Summary

继续使用现有 Swift 5.10、SwiftUI、AppKit 和 SwiftFindCore。结果选择使用 SwiftUI Table 原生 Set selection；目录选择使用 `NSOpenPanel`；复制规则放在 Foundation/Darwin 的独立核心导出器中。

## Frontend

在 `SearchResultsView` 的现有筛选栏下增加紧凑选择/导出行，不增加新窗口、全局工具栏或并行复选框状态。Command/Shift 提供部分选择。

## Backend

无后端和网络服务。`AppModel` 快照当前选中结果、调用现有路径校验、展示目录面板，并异步等待 `FileExporter` 报告。

## Database

不修改 SQLite schema、查询、FTS、分页、历史或索引写入。缺失源仍通过现有 store 删除路径并刷新搜索。

## Filesystem

- 使用 `PathUtilities.normalizeRoot` 和逐路径组件验证相对结构。
- 使用 `lstat` 区分普通文件、目录和符号链接。
- 使用 `copyfile` 的 no-follow/exclusive 标志复制普通文件及其元数据。
- 在最终父目录创建唯一临时目录，复制完成后通过 `renameatx_np(..., RENAME_EXCL)` 排他发布目标。
- 目标父路径出现静态符号链接时拒绝当前项目。

## Testing

在 `SwiftFindCoreTests` 中用临时目录覆盖结构保持、已存在不覆盖、部分失败、根越界、目录、源/目标符号链接、多根冲突和陈旧类型。

## Build and Deployment

保持 SwiftPM 和现有打包脚本，仅更新 `Config/VERSION` 到 1.0.7。`Package.swift` 无需修改。

## Rejected Options

- 自定义复选框选择模型：会与 Table selection 形成双状态并扩大稳定性风险。
- 在 AppModel 中直接同步复制：会阻塞主线程且难以测试。
- 覆盖或自动重命名：与用户确定的跳过策略不符。
- 并发复制：会增加磁盘竞争和冲突顺序不确定性。
