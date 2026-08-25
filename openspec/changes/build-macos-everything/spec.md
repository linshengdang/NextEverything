# Spec

## Behavior Requirements

### Requirement: Empty-state onboarding

应用在没有配置索引根目录时，必须解释其只在本地建立文件名索引，并提供添加个人目录或选择其他目录的操作。

#### Scenario: First launch
- **WHEN** 用户第一次启动 SwiftFind 且没有保存的索引根目录
- **THEN** 搜索输入保持可见但结果区显示空状态，界面提供“添加个人目录”和“选择目录”，且应用不自动扫描任何目录

#### Scenario: Add home directory
- **WHEN** 用户点击“添加个人目录”
- **THEN** 应用添加规范化后的用户个人目录作为根目录、保存配置并立即开始后台索引

### Requirement: Root directory management

用户必须可以添加多个不重叠的索引根目录、移除根目录并手动重建索引。

#### Scenario: Add selected directory
- **WHEN** 用户通过系统目录选择器确认一个可读目录
- **THEN** 目录出现在设置列表中，配置被持久化，应用开始扫描且主窗口仍可操作

#### Scenario: Add duplicate or nested directory
- **WHEN** 用户添加已存在的目录、已索引目录的子目录，或包含现有根目录的父目录
- **THEN** 应用规范化根路径、消除冗余根目录，并保证同一路径不会被重复索引

#### Scenario: Remove directory
- **WHEN** 用户移除一个根目录
- **THEN** 应用停止观察该目录、删除属于该根目录的索引记录、保存新配置，并更新项目总数

### Requirement: Background indexing

应用必须在主线程之外递归扫描根目录，并以事务批次写入索引。

#### Scenario: Initial scan
- **WHEN** 新根目录被添加
- **THEN** 状态显示正在扫描的目录和已发现数量，搜索及窗口操作保持可响应，扫描完成后状态变为就绪

#### Scenario: Reindex
- **WHEN** 用户触发重新索引
- **THEN** 应用取消同一根目录的旧扫描、清理其旧条目、重新扫描，并最终得到无重复路径的最新快照

#### Scenario: Unreadable entry
- **WHEN** 枚举器遇到无权限、损坏或暂时离线的路径
- **THEN** 应用跳过该项、继续其他路径并显示非致命告警，不崩溃且不请求管理员权限

### Requirement: File-system change tracking

应用必须在运行期间监听每个索引根目录，并在变化事件后校准索引。

#### Scenario: Create or modify item
- **WHEN** 已索引根目录中新增项目或项目元数据变化，且 FSEvents 去抖窗口结束
- **THEN** 应用 upsert 当前路径；若它是新目录，还扫描其后代

#### Scenario: Delete or rename item
- **WHEN** 已索引项目被删除或重命名，且 FSEvents 去抖窗口结束
- **THEN** 应用删除不存在路径及其后代的旧记录，并索引事件中仍存在的新路径

#### Scenario: Event overflow or root change
- **WHEN** FSEvents 表示事件丢失、根目录改变或必须扫描子目录
- **THEN** 应用调度对应根目录的完整校准扫描，以正确性优先

### Requirement: Query interpretation

搜索必须对用户输入做稳定、可预测的规范化，不将输入拼接成 SQL。

#### Scenario: Multi-term search
- **WHEN** 用户输入由空白分隔的多个非空关键词
- **THEN** 应用执行大小写和变音符号不敏感的 AND 匹配，每个关键词必须出现在名称或完整路径中

#### Scenario: Literal wildcard characters
- **WHEN** 查询包含 `%`、`_` 或 `\`
- **THEN** 这些字符按普通文件名字符匹配，而不是作为 SQL LIKE 通配符或转义注入

#### Scenario: Empty query
- **WHEN** 输入仅包含空白或被清空
- **THEN** 应用取消/忽略旧查询，不读取全表，并展示搜索引导而非全部文件

### Requirement: Instant result delivery

应用必须限制结果量、保持稳定排序，并防止异步竞态显示过期结果。

#### Scenario: Rapid typing
- **WHEN** 用户在前一个搜索完成前继续输入
- **THEN** 旧结果不能覆盖较新查询的结果，最后显示的结果必须对应当前搜索框文本

#### Scenario: Result ranking and limit
- **WHEN** 匹配结果超过 500 条
- **THEN** 只返回前 500 条，名称完全匹配优先于名称前缀，名称匹配优先于仅路径匹配，同等级按短名称与路径稳定排序

### Requirement: Result presentation and actions

结果必须提供足以识别项目的信息和安全的非破坏性操作。

#### Scenario: Display results
- **WHEN** 搜索返回文件和文件夹
- **THEN** 表格展示系统图标、名称、父目录、种类、格式化大小和修改时间，并允许键盘选择

#### Scenario: Open selected item
- **WHEN** 用户双击结果或在选中结果时按 Return
- **THEN** 应用请求系统使用默认处理程序打开该路径

#### Scenario: Reveal and copy path
- **WHEN** 用户从工具栏或上下文菜单选择“在 Finder 中显示”或“复制路径”
- **THEN** 应用分别选中 Finder 中的项目或将完整路径写入系统剪贴板

#### Scenario: Stale result
- **WHEN** 用户操作的结果在索引后已经不存在
- **THEN** 应用显示非阻塞错误、从索引中删除失效项并刷新当前结果

### Requirement: Local privacy

应用只能使用本机存储和用户授权的文件系统范围。

#### Scenario: Normal operation
- **WHEN** 用户索引和搜索文件
- **THEN** 应用不读取文件内容、不发起网络请求、不上传路径，也不自动提升权限

### Requirement: Installable distribution

项目必须能以标准 macOS 应用包和磁盘映像交付。

#### Scenario: Build application
- **WHEN** 开发者运行应用构建脚本
- **THEN** 脚本产生结构正确、Info.plist 有效、可执行文件存在且通过 ad-hoc 签名验证的 `dist/SwiftFind.app`

#### Scenario: Build DMG
- **WHEN** 开发者运行 DMG 构建脚本
- **THEN** 脚本产生版本化 DMG，挂载后包含 `SwiftFind.app` 和指向 `/Applications` 的快捷方式

## Error Handling

- 数据库打开、schema 初始化或迁移失败：主窗口进入错误状态，保留错误说明和重试/重建入口，不继续假装索引成功。
- 目录选择被取消：不改变配置，不显示错误。
- 目录不存在/外接磁盘离线：根目录保留但标记不可用，不删除其他根目录的数据；重新可用后允许重建。
- 扫描取消：已提交批次保持数据库一致；新扫描可以安全覆盖同一路径。
- FSEvents 无法启动：显示告警，保留手动重建能力。
- 打开或 Finder 显示失败：显示非模态错误，并校验该路径是否应从索引移除。
- DMG 工具或签名失败：构建脚本非零退出，不留下被误认为成功的最终 DMG。
