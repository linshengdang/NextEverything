# Design

## Architecture

现有单进程分层保持不变：NextEveryThing SwiftUI executable → SwiftFindCore → SQLite/FSEvents。重命名只触及 executable/发行层和 legacy resolver。

## Module Boundaries

- `Package.swift`、`Sources/NextEveryThing`：产品 target 与 app scene。
- `Config/VERSION`、`Config/Info.plist`、`Config/NextEveryThing.icns`：版本和 bundle 身份。
- `RootPreferences.swift`：有序 legacy UserDefaults 候选。
- `IndexStorage.swift`：有序 Application Support 数据库候选。
- `scripts/*`：NextEveryThing app/DMG/验证路径。
- `README.md`：用户安装、升级和命令。

## Data Flow

启动时先检查 NextEveryThing 新偏好；未设置才遍历 MyEverything、SwiftFind 候选并把第一个存在的值保存到新域。数据库 resolver 先查新路径，再查两个旧路径；旧库只返回路径，不移动。

## Key Decisions

- 精确保留 `NextEveryThing` 大小写作为显示名、target 和文件名。
- bundle identifier 使用全小写 `com.local.nexteverything`。
- icon 像素内容不变，只重命名资源以和 bundle 一致。
- 版本号升为 1.0.2，因为品牌改名构成新的发行版本。

## Risks and Mitigations

- 新 bundle 看不到 MyEverything 偏好：显式增加双 legacy candidates 和优先级测试。
- MyEverything 用户已有新数据库：IndexStorage 增加中间候选，避免错误回退到更旧 SwiftFind。
- 脚本漏改名称：verify-dist 对 plist、icon、app、DMG 和挂载内容逐项断言。
