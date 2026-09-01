# NextEveryThing

[![CI](https://github.com/linshengdang/NextEverything/actions/workflows/ci.yml/badge.svg)](https://github.com/linshengdang/NextEverything/actions/workflows/ci.yml)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple)](https://www.apple.com/macos/)
[![Swift 5.10](https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![MIT License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="Assets/NextEveryThingIcon-1024.png" width="128" alt="NextEveryThing 应用图标">
</p>

<p align="center">
  一款快速、私密、原生的 macOS 文件名搜索工具。<br>
  灵感来自 Windows Everything，面向百万级文件集合设计。
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="https://github.com/linshengdang/NextEverything/releases">发布版本</a> ·
  <a href="CONTRIBUTING.md">参与贡献</a>
</p>

> [!IMPORTANT]
> NextEveryThing 只索引文件和目录的名称、路径及少量元数据，**不会**读取或检索文件内容。

## 为什么选择 NextEveryThing？

Finder 和 Spotlight 适合通用搜索，但在 Mac 上只按文件名查找时，即使面对一百多万条记录，也应该尽快看到结果。NextEveryThing 使用本地 SQLite 索引并发查询独立目录，让较快分区的首批结果先显示，慢分区继续追加。

- 支持 macOS 13 及以上版本的原生 SwiftUI 应用
- 完全本地运行：无账号、无网络请求、无分析统计、无数据上传
- 支持字面量、通配符、AND 联合条件和正则表达式
- 持久化四路目录扫描队列，完整扫描可断点恢复
- 使用 FSEvents 自动更新新增、修改、移动和删除的文件
- 最多三路有界只读查询任务，结果渐进显示
- 显示查询进度、已用时间和预估剩余时间
- 支持结果内二次筛选和 8 个临时查询历史页面
- 支持文件独立勾选、三态全选，以及不覆盖已有项目的扁平导出
- 缓存、并发和结果数量都有硬上限，内存占用可控
- 绿色 DMG，无守护进程和特权后台服务

## 安装

预构建 DMG 会在可用时发布到仓库的 [Releases 页面](https://github.com/linshengdang/NextEverything/releases)。如果暂时没有 DMG，请使用下方的源码构建说明。

1. 从 Releases 下载 `NextEveryThing-<version>.dmg`。
2. 打开 DMG，把 `NextEveryThing.app` 拖到 `Applications`。
3. 启动应用，在设置中勾选需要建立索引的位置。

当前社区构建使用 ad-hoc 签名，尚未经过 Apple 公证。如果 Gatekeeper 阻止首次启动，请在 Finder 中按住 Control 点击应用，选择“打开”并确认。受保护目录仍受 macOS 隐私权限控制；只有确实需要索引这些目录时才授予完全磁盘访问权限。

## 查询语法

查询同时匹配标准化后的文件名和完整路径，并忽略大小写、变音符号及全半角差异。

| 目标 | 查询 | 说明 |
|---|---|---|
| 字面包含 | `基础架构` | 名称或路径中包含该文字 |
| 多个条件 | `年度 报告` | 空格分隔的条件使用 AND 语义 |
| 显式 AND | `*.pdf AND 基础架构` | 也支持 `&&`、`并且`、`并且包含` |
| 文件扩展名 | `*.pdf` 或 `\*.pdf` | `*` 匹配任意长度字符 |
| 单字符通配 | `report-?.pdf` | `?` 匹配一个字符 |
| 混合通配 | `基础架构\*.pdf` | 固定文字和通配符可组合 |
| 正则表达式 | `regex:^报告-[0-9]+\.pdf$` | 真正正则必须带 `regex:` 前缀 |

例如：

```text
*.pdf 基础架构
\*.pdf 并且包含 基础架构
regex:^基础架构.*\.pdf$
```

无效正则会在查询开始前提示错误。结果表上方的筛选栏支持同一套语法，只筛选当前已显示的结果，不再次访问数据库。按 <kbd>⌘</kbd><kbd>F</kbd> 可以直接聚焦筛选栏。

## 导出勾选文件

每个普通文件结果都有独立的导出复选框。表格行聚焦与导出勾选互不影响：打开、在 Finder 中显示和复制路径只作用于当前聚焦行，导出则使用所有已勾选文件。目录行不能勾选。

全选框按当前筛选后可见的普通文件显示未选、部分选择或全选状态。全选只捕获点击时的当前结果快照；渐进查询之后追加的文件不会自动勾选。切换主查询或历史页面会清空聚焦和勾选，结果筛选也会移除已经不可见的勾选项。

点击“导出勾选文件…”后，每个文件都会直接复制到同一个所选目录，不重建源目录结构。任何已有文件、目录或符号链接都不会被覆盖或删除。重名时按 `report.pdf`、`report (1).pdf`、`report (2).pdf` 的顺序自动分配名称。单个文件失败不会中止其余文件，完成后会汇总各项数量。

## 索引位置

设置页以勾选列表提供常用目录、个人目录、挂载磁盘和整台 Mac。嵌套选择会自动合并，避免同一子树被重复扫描。

互不包含的根目录可以并发查询。例如 Workspace 很大时，可以勾选 Workspace 和其他同级目录，不要同时勾选覆盖它们的共同父目录，这样 Workspace 就能成为独立查询分区。

索引默认保存在：

```text
~/Library/Application Support/NextEveryThing/index.sqlite3
```

升级时可以发现旧版 MyEverything 和 SwiftFind 数据库。删除应用不会暗中删除用户的索引数据。

## 工作原理

```text
勾选的根目录
  -> 持久扫描队列（最多 4 个 worker）
  -> 单个 SQLite WAL writer
  -> 标准化路径表 + FTS5 trigram 候选索引
  -> FSEvents 增量维护

查询
  -> 解析字面量 / glob / AND / regex
  -> 精确根目录分区（最多 3 个只读 worker）
  -> 键集分页候选
  -> 完整 LIKE 或 regex 权威复核
  -> 渐进发布并去重（最多 500 条）
```

FTS5 只负责缩小候选集，每条候选仍会经过完整字面量、glob 或 regex 校验，因此加速不会牺牲正确性。单 WAL 数据库、固定并发上限、每个 reader 8 MiB 页缓存、500 条结果上限和 `8 × 500` 历史上限共同控制资源占用。

完整架构与开发流程见[开发手册](docs/NextEveryThing-Development-Guide.md)。

## 性能数据

1.0.6 在 Apple Silicon release 构建上的代表性结果：

| 工作负载 | 结果 |
|---|---:|
| 100 万条合成记录：构建及增量维护 FTS | 34.516 秒 |
| 100 万条热 trigram 查询 | 0.487 毫秒 |
| 对当前 500 条结果做本地筛选 | 0.402 毫秒 |
| 真实 `~/workspace` 1,326,839 条：冷扫描及写入 | 189.861 秒 |

合成数据库插入低于一分钟，不代表所有真实磁盘都能在一分钟内完成冷索引。APFS 遍历、权限检查、package 数量和大量小目录会主导真实耗时。普通启动会复用 ready 索引，后续变化由 FSEvents 增量维护。

## 从源码构建

环境要求：

- macOS 13 或更高版本
- 带 Swift 5.10 工具链的 Xcode
- macOS 自带 SQLite3

```bash
git clone https://github.com/linshengdang/NextEverything.git
cd NextEverything
swift build
swift run NextEveryThing
```

运行测试并构建绿色 DMG：

```bash
xcrun swift test
swift build -c release
./scripts/build-dmg.sh
./scripts/verify-dist.sh
```

`Config/VERSION` 是唯一版本来源。Developer ID 签名和公证是构建脚本支持的可选发布步骤；默认本地包使用 ad-hoc 签名。

## 项目结构

```text
Sources/NextEveryThing/       SwiftUI 应用及状态协调
Sources/SwiftFindCore/        查询、扫描、FSEvents、SQLite 和搜索引擎
Tests/SwiftFindCoreTests/     正确性、并发与回归测试
openspec/                     Discovery-first 产品规格
docs/                         架构与开发手册
scripts/                      App、DMG 及分发验证脚本
```

## 参与贡献

欢迎提交 Issue 和 Pull Request。用户可见行为、架构或性能策略变化，需要先使用项目的 discovery-first OpenSpec 工作流，再开始实现。环境配置、测试和提案方式见 [CONTRIBUTING.md](CONTRIBUTING.md)。

安全问题优先使用 [GitHub 私密漏洞报告](https://github.com/linshengdang/NextEverything/security/advisories/new)；如果入口尚未启用，请按 [SECURITY.md](SECURITY.md) 中的备用流程处理。

## 开源许可

NextEveryThing 使用 [MIT License](LICENSE)。
