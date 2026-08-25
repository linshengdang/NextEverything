# Requirement

## Product Goal

发布 MyEverything 1.0.1：统一版本与品牌，提供无需手动导入的目录勾选、glob 与正则搜索，并将当前 MacBook 约百万级可访问文件的首次路径索引控制在 60 秒目标内。

## Users

- 从 SwiftFind 0.1.0 升级、需要保留现有目录和索引的当前用户。
- 希望像 Everything 一样输入 `*.pdf` 或 `*关键字*` 搜索的 macOS 用户。
- 不熟悉文件选择器，希望直接勾选“个人目录”“下载”“工作空间”或“整台 Mac”的用户。

## Functional Requirements

1. `Config/VERSION` 必须保存 `1.0.1`，构建脚本、Info.plist、应用包和 DMG 文件名从该单一值生成。
2. 产品、Swift executable target、应用显示名、bundle identifier、图标文件、DMG 卷名和分发验证必须使用 MyEverything。
3. 新应用首次启动时，若新偏好为空，必须读取 `com.local.swiftfind` 的 `indexedRoots`；若旧数据库存在且新数据库不存在，必须原位复用旧数据库，不复制或删除。
4. 普通无通配符词继续执行 literal contains、多词 AND 和 folding。
5. 含 `*` 或 `?` 的词自动执行 glob；`\*`/`\?` 兼容为相同 wildcard。`*.pdf` 匹配以 `.pdf` 结尾的名称或路径，`*xxx*` 匹配任意位置。
6. `regex:` 后的完整文本作为正则表达式，对原始 name 或 path 做忽略大小写匹配；无效表达式必须在 UI 显示可理解错误，不能崩溃。
7. 新查询仍可取消旧 SQLite 语句，regex 全表回退也必须可中断。
8. 设置页必须展示动态 IndexLocation 列表和 checkbox，至少包括整台 Mac、个人目录、桌面、文稿、下载、工作空间、图片、音乐、影片、已挂载外部卷和升级遗留根。
9. 勾选/取消必须更新最小根集合、FSEvents、数据库根记录和扫描任务；被已选父目录覆盖的子位置必须显示“已包含”且不能产生重复扫描。
10. 全新安装默认选择个人目录；升级保持旧选择。
11. 初次 path-only scanner 不得逐项读取 size/modified date，仍需正确标记目录、跳过 package 后代且不跟随 symlink 后代。
12. 初次多根扫描必须作为一个 bulk FTS session，所有根完成后只 rebuild 一次 detail-none trigram 索引。
13. 普通 literal/glob 查询必须由三字符 trigram 候选加最终 LIKE 复核；短模式和无安全候选 regex 才允许全表回退。

## Non-Functional Requirements

- 当前 MacBook 现有 Downloads + workspace 范围约 90–116 万行，release 冷建 items + FTS 的实测目标 ≤ 60 秒。
- 100 万条合成 benchmark 必须继续 < 60 秒，选择性 literal/glob 查询目标 < 100 ms。
- 目录列表首次出现不触发阻塞式全盘计数；卷发现和路径存在性检查应快速完成。
- 旧 SQLite 行、root_state 和 FSEvents checkpoint 必须无损升级到 schema v3。
- 不读取内容、不联网、不绕过 TCC，不新增外部依赖或常驻服务。
- 自动测试覆盖版本一致性、品牌残留扫描、glob/regex、location catalog、旧偏好迁移、schema v3、fast scanner、性能与 DMG。

## Scope

范围内：MyEverything 1.0.1 重命名、单版本源、旧数据兼容、glob/regex 查询、勾选目录 UX、path-only scanning、FTS detail-none v3、真实/合成 benchmark、DMG。

范围外：移动当前 workspace 文件夹、删除旧 SwiftFind 数据、文件内容搜索、自动请求完全磁盘访问、Intel/公证、确保不可访问系统目录也在 60 秒内。
