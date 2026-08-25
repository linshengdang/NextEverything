# Spec

## Behavior Requirements

### Requirement: Release identity comes from one version source

#### Scenario: Build default release
- **WHEN** 构建脚本没有传入 VERSION override
- **THEN** 它读取 `Config/VERSION` 的 `1.0.1`，生成 `MyEverything.app` 和 `MyEverything-1.0.1.dmg`，Info.plist short version 与之相同

### Requirement: SwiftFind upgrades retain user state

#### Scenario: New preferences are empty and old roots exist
- **WHEN** MyEverything 首次加载 roots
- **THEN** 读取旧 `com.local.swiftfind` 的 indexedRoots，写入新域并保持最小根语义

#### Scenario: Only legacy database exists
- **WHEN** `MyEverything/index.sqlite3` 不存在而 `SwiftFind/index.sqlite3` 存在
- **THEN** MyEverything 原位打开旧数据库并做 schema v3 迁移，不复制、不删除、不清空

### Requirement: Literal, glob, and regex are explicit and compatible

#### Scenario: Literal terms
- **WHEN** 输入 `annual report`
- **THEN** 两词分别按任意位置字面包含并以 AND 组合

#### Scenario: Extension glob
- **WHEN** 输入 `*.pdf` 或 `\*.pdf`
- **THEN** `*` 匹配任意序列，结果名称或路径以 `.pdf` 结尾，大小写不敏感

#### Scenario: Contains glob
- **WHEN** 输入 `*xxx*`
- **THEN** 匹配名称或路径任意位置包含 xxx 的项目

#### Scenario: Single-character wildcard
- **WHEN** 输入 `report-?.pdf`
- **THEN** `?` 恰好匹配一个字符

#### Scenario: True regular expression
- **WHEN** 输入 `regex:^report-[0-9]+\.pdf$`
- **THEN** `regex:` 后完整模式以 case-insensitive ICU regex 匹配名称或完整路径

#### Scenario: Invalid regular expression
- **WHEN** 输入 `regex:[abc`
- **THEN** 搜索不执行，UI 显示“正则表达式无效”及编译错误，不发布旧结果

### Requirement: Fast queries use safe candidate trigrams

#### Scenario: Literal or glob has fixed text
- **WHEN** 任一必需 literal fragment 含至少 3 个规范化字符
- **THEN** 每个滑动三字符 token 以 FTS MATCH AND 组合；最终 LIKE glob/literal 条件复核顺序和边界

#### Scenario: Regex or short glob has no safe token
- **WHEN** 不能证明某个 trigram 必须出现
- **THEN** 允许可取消的全表 REGEXP/LIKE 回退，不得用可能造成假阴性的候选

### Requirement: Index locations are selectable without importing

#### Scenario: Open settings
- **WHEN** 设置窗口出现
- **THEN** 显示带图标、名称、路径、状态和 checkbox 的可用位置列表

#### Scenario: Select a location
- **WHEN** 勾选未被父根覆盖的位置
- **THEN** 保存 roots、启动索引并重启 watcher

#### Scenario: Parent already selected
- **WHEN** 个人目录已选且文稿位于其下
- **THEN** 文稿显示“已由个人目录包含”，不创建重复 root 或扫描

#### Scenario: Mounted volume changes
- **WHEN** 设置页刷新位置或重新打开
- **THEN** 当前 `/Volumes` 下可用卷出现在列表，卸载卷不再作为新候选但已配置 legacy root 仍显示

### Requirement: Cold indexing prioritizes paths

#### Scenario: Initial scan enumerates a file
- **WHEN** scanner 在 bulk replacement 中获得 URL
- **THEN** 从枚举 URL 构建 path/name/parent/directory 和 normalized text，不逐项读取 fileSize/contentModificationDate

#### Scenario: Multiple empty-database roots scan
- **WHEN** 首次勾选多个 roots
- **THEN** 所有扫描共享禁用 FTS update 的 bulk session；各 root generation 完成后只在全部 task 结束时做一次 FTS rebuild

#### Scenario: Existing index reconciles
- **WHEN** 非空数据库做 generation rescan
- **THEN** 未变化 normalized_path 不重写 trigram token，完成时只删除 stale rows

### Requirement: Current Mac performance target

#### Scenario: Benchmark selected current roots
- **WHEN** release benchmark 扫描当前 Downloads + workspace 的全部可访问路径并建立空数据库 FTS
- **THEN** 总用时目标不超过 60 秒，输出枚举数、跳过数、数据库大小和分阶段耗时

## Error Handling

- 不可访问目录显示告警并保留其他勾选项，不绕过 macOS 权限。
- regex 编译错误属于输入错误，不写 warning banner 的数据库损坏文案。
- schema > 3 拒绝降级；v2→v3 FTS rebuild 中断后下次启动重试。
- legacy database 被旧进程锁定时遵守 busy timeout 并提示先退出旧版。
- 真实 benchmark 超过 60 秒时不得伪报通过；记录实测并继续定位可安全优化项。
