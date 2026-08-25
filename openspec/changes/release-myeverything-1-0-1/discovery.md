# Discovery

## Inferred Requirements

- 单一版本源为 `1.0.1`，应用 About/Info.plist、DMG 文件名和验证脚本必须一致；后续只改一个版本文件。
- 用户可直接输入 `*.pdf`、`*xxx*`，其中 `*` 匹配任意字符序列、`?` 匹配单个字符；为了满足“正则表达式”，另用 `regex:` 前缀启用 ICU 正则。
- 产品名、Swift package/executable、bundle display name、图标资源、DMG 卷名及文档统一为 MyEverything；内部索引 core 类型可保留兼容命名，不强制重写稳定模块。
- 设置页显示预置可用目录：整台 Mac、个人目录、桌面、文稿、下载、工作空间、图片、音乐、影片和已挂载外部卷；通过 checkbox 开关。
- 旧的自定义根仍显示为“已有目录”，避免升级后丢失；不再要求通过文件选择面板导入。
- 旧 SwiftFind UserDefaults 和 Application Support 数据自动迁移到 MyEverything，优先复用百万级索引。
- 新建索引的热路径不应读取每个文件的大小/修改日期；先建立路径索引，展示时再按需读取元数据。
- FTS 改为更紧凑的 detail-none trigram，并用三字符 token 候选 + 最终 LIKE/REGEXP 复核语义。

## Missing Decisions

- “项目改名”是否包括磁盘上的工作目录 `everything/`。默认不移动当前 workspace 根目录，以免破坏工具路径；代码项目、产品和发行物全部改名。
- “当前 MacBook 上的所有”是否包括 SIP/TCC 拒绝访问的系统和其他用户目录。应用无法绕过 macOS 权限，因此默认定义为用户勾选根下所有可访问路径。
- 正则表达式是否必须每次自动识别。默认不用启发式自动识别，`regex:` 显式进入正则模式，避免普通文件名里的 `[]()+` 意外改变含义。
- 是否保留大小/修改时间列。默认保留 UI，但初扫期间可为空；搜索结果返回后异步补充当前页元数据。

## Recommended Defaults

- 新文件 `Config/VERSION` 是唯一版本源，内容 `1.0.1`。
- 新 bundle id 为 `com.local.myeverything`，Application Support 为 `MyEverything`；首次启动安全移动/复制旧索引，旧文件保留到迁移验证成功。
- 设置列表默认保持旧选择；全新安装默认勾选“个人目录”，用户可一键改为“整台 Mac”。
- 通配符自动生效；反斜杠加星号 `\*` 也按用户示例兼容为 wildcard `*`。真正查找字面量星号不作为本版本重点。
- `regex:<pattern>` 对名称或完整规范化路径执行正则；无安全固定 trigram 的正则允许回退扫描，并支持取消。
- FileScanner 使用无 per-item stat 的 path-only 枚举、16,384 批次、快速初始 INSERT；结果元数据异步 hydrate。
- FTS5 使用 `detail=none, columnsize=0`，MATCH 只包含恰好三字符的 trigrams，最终模式过滤保证无假阳性。

## Must-Have

- MyEverything 1.0.1 完整改名、单版本源、旧数据迁移。
- `*.pdf`、`*xxx*`、`?` 和 `regex:` 查询及错误提示。
- 可勾选的动态目录列表，不依赖 NSOpenPanel 才能开始。
- 当前 MacBook 现有约 90–116 万条可访问范围，release 端到端冷建索引目标 ≤ 60 秒；输出真实计时。
- 旧字面查询、folding、多词 AND、取消、FSEvents、generation 行为不回归。
- 新 DMG、签名/架构/挂载验证和 OpenSpec review。

## Nice-to-Have

- 索引目录列表显示每个位置的估算条目数和权限状态。
- 正则语法帮助 popover 与最近查询历史。
- 首次扫描完成后低优先级补齐全部元数据。

## Out of Scope

- 绕过 macOS 完全磁盘访问权限、索引其他用户不可访问数据。
- 文件内容正则、OCR、云同步、LaunchAgent。
- Intel universal、公证、自动更新。
- 本次移动 workspace 父目录或删除旧 SwiftFind 数据目录。

## Questions for User

没有需要阻塞实现的问题。上述默认把示例当作 glob，同时通过 `regex:` 补全真正正则；“所有”按当前用户可访问路径定义，并以本机实测报告是否达到 60 秒。
