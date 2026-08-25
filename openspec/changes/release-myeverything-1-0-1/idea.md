# Idea

## Rough Idea

把现有 SwiftFind 升级为 **MyEverything 1.0.1**：版本号随发行文件名变化，搜索支持 `*.pdf`、`*xxx*` 等通配符及真正的正则表达式，索引目录改为可勾选列表，并继续把当前 MacBook 的索引构建压缩到 1 分钟目标内。

## Initial Goal

交付 `MyEverything-1.0.1.dmg`，让用户无需手动导入目录即可勾选常用位置或整台 Mac；兼容旧 SwiftFind 配置和索引；在当前约 90–116 万条规模上实现 60 秒内的首次索引目标，并保持毫秒级普通查询。

## Known Constraints

- 继续使用 macOS 13+、Apple Silicon、SwiftUI、SQLite、离线免安装 DMG。
- 不读取文件内容、不联网、不安装后台服务。
- 旧数据位于 `~/Library/Application Support/SwiftFind`，旧偏好域为 `com.local.swiftfind`，不能直接丢失。
- 用户示例是 glob 通配符语法；同时需要提供明确的真正正则入口，避免把 glob 与 regex 混淆。
- macOS 隐私保护、不可访问目录和外接卷速度可能影响“整台 Mac”的绝对时间；性能验收以当前机器可访问文件及当前约百万级索引范围为准。
