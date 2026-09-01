# Technology Selection

## Decision Summary

继续使用 Swift 5.10、SwiftUI、AppKit 和 SwiftFindCore。Table 使用单值 selection 保留稳定的行操作，导出勾选使用独立 Set；三态全选通过文件内私有 `NSViewRepresentable` 包装 `NSButton`；文件复制继续使用 Foundation/Darwin 导出器。

## Frontend

- 在现有 Table 最前增加窄 checkbox 列，目录 checkbox 禁用。
- 在现有选择栏中放置三态全选 checkbox、已勾选数量、清空和导出按钮。
- 不增加窗口、全局菜单或共享 UI 组件。

## App State

- `selectedID` 表示当前聚焦行。
- `checkedIDs` 表示当前可见、待导出的普通文件。
- `AppModel` 继续负责查询/历史/筛选协调、`NSOpenPanel`、失效路径校准和报告展示。

## Filesystem

- 使用 `PathUtilities.normalizeRoot` 和相对组件验证源属于索引根。
- 使用 `lstat` 区分普通文件、目录和符号链接。
- 使用 `copyfile` no-follow/exclusive 标志复制普通文件及元数据。
- 在目标根目录创建唯一 staging 目录，复制一次后通过 `renameatx_np(..., RENAME_EXCL)` 依次尝试原名和数字后缀。
- 不创建目标子目录，已有任何类型的候选项目都只触发下一个名称。

## Testing

在 `SwiftFindCoreTests` 中覆盖扁平路径、连续后缀、隐藏文件、多扩展名、同目录导出、已有目录/链接、逐项继续、根越界、源链接、陈旧类型和并发发布。

## Build and Deployment

保持 SwiftPM 和现有打包脚本，仅更新 `Config/VERSION` 到 1.0.8。

## Rejected Options

- 继续共用 Table 多选与 checkbox：普通行点击会清除勾选，易造成误操作。
- 预检查目标后直接移动：检查与发布之间存在竞争覆盖风险。
- 每个候选重新复制：重名较多时会产生无必要的大文件重复 I/O。
- 并发处理同一批次：会使后缀顺序不确定并增加磁盘竞争。
