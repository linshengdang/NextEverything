# Spec

## Behavior Requirements

### Requirement: Product identity is NextEveryThing 1.0.2

所有发行级身份必须一致。

#### Scenario: Inspect the application bundle
- **WHEN** 用户或验证脚本读取 Info.plist
- **THEN** 显示名、可执行文件和图标为 NextEveryThing，bundle 为 com.local.nexteverything，版本为 1.0.2

#### Scenario: Mount the DMG
- **WHEN** 挂载 `NextEveryThing-1.0.2.dmg`
- **THEN** 卷内包含 `NextEveryThing.app` 与 Applications 链接

### Requirement: Previous products upgrade without losing state

#### Scenario: Upgrade from MyEverything
- **WHEN** NextEveryThing 新域没有 indexedRoots 而 MyEverything 域存在
- **THEN** 迁移 MyEverything roots，并在新库不存在时原位复用 MyEverything 数据库

#### Scenario: Upgrade directly from SwiftFind
- **WHEN** 新域和 MyEverything 域都没有 roots/数据库而 SwiftFind 存在
- **THEN** 迁移 SwiftFind roots 并原位复用 SwiftFind 数据库

#### Scenario: New state already exists
- **WHEN** NextEveryThing 已有 roots 或数据库
- **THEN** 不被任何旧产品状态覆盖

### Requirement: Existing features remain available

#### Scenario: Search and configure roots
- **WHEN** 用户启动 NextEveryThing
- **THEN** 仍可使用 literal、glob、regex 搜索和 checkbox 索引位置设置

## Error Handling

- 旧偏好或数据库不存在时视为全新安装，不报错。
- 旧数据库存在但无法打开时显示现有数据库错误，不复制或删除原文件。
- 构建产物名称、版本、bundle 或图标不一致时验证脚本失败。
