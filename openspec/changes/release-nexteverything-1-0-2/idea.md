# Idea

## Rough Idea

将刚完成的 MyEverything macOS 文件搜索应用正式更名为 **NextEveryThing**，保持现有搜索、索引、目录勾选、旧数据兼容和绿色 DMG 功能不变。

## Initial Goal

交付 `NextEveryThing-1.0.2.dmg`，让应用显示名、可执行文件、Bundle、图标资源、DMG 卷名、脚本和文档都使用新名称。

## Known Constraints

- 遵循现有单版本源规则，本次发行从 1.0.1 升到 1.0.2。
- 继续使用 SwiftUI + SwiftFindCore + SQLite，不做架构重写。
- 新 bundle 必须继续迁移 `com.local.swiftfind` 的旧目录偏好，并复用既有 SwiftFind 数据库。
- 不删除用户数据库；旧 MyEverything 发行构建仅从 `dist` 中移出。
- 保持 arm64、ad-hoc 签名和绿色 DMG 交付形态。
