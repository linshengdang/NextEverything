# Technology Selection

## Decision Summary

保持 Swift 6/SwiftUI、SwiftFindCore actor、SQLite3、Swift Package Manager、XCTest 和 shell DMG 脚本；本次只增加多级 legacy resolver。

## Frontend

继续使用现有 SwiftUI。只更新 app scene 名称和用户可见文案，不调整布局。

## Backend

无后端、无网络服务。

## Database

继续使用 SQLite schema v3。通过路径 resolver 选择新库或旧库，不迁移大文件。

## Testing

扩展 RootPreferences 和 IndexStorage XCTest，随后运行完整 XCTest、plist、codesign 和只读 DMG 挂载验证。

## Build and Deployment

SwiftPM release 构建，脚本从 `Config/VERSION` 读取 1.0.2，组装 arm64 ad-hoc signed `NextEveryThing.app` 与压缩 DMG。

## Architecture

- UI/executable target：NextEveryThing。
- 内部 library：SwiftFindCore，保持不变。
- legacy preferences：有序候选 MyEverything → SwiftFind。
- legacy databases：有序候选 NextEveryThing → MyEverything → SwiftFind。

## Rejected Options

- 重命名 SwiftFindCore：无用户收益且扩大回归面。
- 复制旧 SQLite 到新目录：百万级数据库复制慢并占用额外磁盘。
- 重绘图标：用户只要求改名，当前图标已经是新设计。

## Upgrade Path

未来版本继续只改 `Config/VERSION`；若再次改品牌，把上一品牌追加到有序 legacy 列表即可。
