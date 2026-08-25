# Requirement

## Product Goal

发布 **NextEveryThing 1.0.2**，只改变产品身份和升级兼容层，不回退 MyEverything 1.0.1 已有的搜索、索引、目录勾选、图标视觉和绿色 DMG 能力。

## Users

- 全新安装 NextEveryThing 的 macOS 用户。
- 从 MyEverything 1.0.1 升级的用户。
- 从 SwiftFind 0.1.0 直接升级的用户。

## Functional Requirements

1. `Config/VERSION` 为 `1.0.2`，应用包和 DMG 默认从该文件读取版本。
2. Package、executable target、app scene、显示名、bundle identifier、图标资源、DMG 文件名和卷名使用 `NextEveryThing`。
3. 新 bundle 为 `com.local.nexteverything`。
4. 新偏好未设置时先迁移 `com.local.myeverything` 的 indexedRoots；若不存在再迁移 `com.local.swiftfind`。
5. 数据库优先使用 `Application Support/NextEveryThing/index.sqlite3`；不存在时依次原位复用 MyEverything、SwiftFind 数据库。
6. 不复制、删除或重建可直接复用的用户数据库。
7. literal/glob/regex、目录 checkbox、FSEvents 和 Finder 操作保持现有行为。
8. 生成 `dist/NextEveryThing.app` 与 `dist/NextEveryThing-1.0.2.dmg`。

## Non-Functional Requirements

- macOS 13+、arm64、SwiftUI、SQLite3、无外部依赖。
- 常规 42 项以上 XCTest 通过；新增双重迁移优先级测试。
- plist 名称、版本、bundle、icon、签名和 DMG 挂载内容自动校验。
- 旧品牌只允许出现在内部 SwiftFindCore 名称、兼容迁移常量和历史 OpenSpec 中。

## Scope

范围内：品牌重命名、版本升级、双旧版本迁移、脚本/文档/测试、DMG。

范围外：搜索和性能架构改写、内部 Core 模块改名、workspace 目录移动、Intel、公证。
