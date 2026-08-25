# Technology Selection

## Decision Summary

| Concern | Decision |
|---|---|
| UI | SwiftUI，最低 macOS 13 |
| Application language | Swift 6 工具链，Swift 5 language mode 以保持 macOS 13 兼容与平滑并发迁移 |
| Backend | 无网络后端；进程内索引协调服务 |
| Database | macOS 系统 SQLite3，WAL 模式 |
| File change feed | CoreServices FSEvents |
| Tests | Swift Package Manager + XCTest；临时 SQLite 数据库与临时目录 |
| Build | Swift Package Manager，Shell 脚本组装 `.app` |
| Distribution | ad-hoc codesign + `hdiutil` 生成 DMG |
| Runtime dependencies | 无第三方依赖 |

## Frontend

选择 **SwiftUI**。它提供 macOS 原生窗口、表格、文件选择器、键盘命令、深浅色适配和辅助功能语义，且不需要附带浏览器运行时。

AppKit 仅用于 SwiftUI 尚未直接覆盖的系统行为：`NSOpenPanel` 选择目录、`NSWorkspace` 打开/显示文件、剪贴板与窗口聚焦。

最低版本选择 macOS 13，兼顾现代 SwiftUI API 与较广的 MacBook 覆盖范围。工作产物优先验证当前 Apple Silicon 开发机；构建脚本提供 `ARCHS` 参数，为工具链可用时的通用构建保留路径。

## Backend

不需要服务器或独立守护进程。应用进程内包含以下本地服务：

- 索引协调器：管理根目录、扫描任务、取消、状态和重建。
- 文件扫描器：后台递归枚举目录并分批产生记录。
- FSEvents 观察器：接收变化并经过去抖后校准受影响路径。
- 搜索服务：在串行 SQLite actor 中执行参数化查询。

进程退出后不继续扫描；再次启动时复用持久数据库并重新建立 FSEvents 监听。这足以满足 MVP，也避免首版引入 LaunchAgent 的安装、升级和权限复杂度。

## Database

选择系统 **SQLite3**，数据库位于 `~/Library/Application Support/SwiftFind/index.sqlite3`。

理由：

- 能持久化数十万到百万路径而不把全部记录保存在内存。
- 单文件、事务、唯一约束和 WAL 适合并行读写场景。
- macOS 自带，不增加包体和供应链依赖。
- 可通过临时数据库进行稳定的集成测试。

核心表 `items` 以 `path` 为主键，保存 `root_path`、`name`、`parent_path`、折叠后的 `normalized_name`/`normalized_path`、目录标记、大小和修改时间。按根目录和规范化名称建立索引。查询使用绑定参数和转义后的 `LIKE` 模式；首版不依赖系统 SQLite 是否启用 FTS5/trigram 扩展。

启用 `journal_mode=WAL`、`synchronous=NORMAL`、`busy_timeout`，扫描批次在事务中 upsert。数据库 schema 带版本表，以便后续迁移。

## Testing

- `QueryParserTests`：空白、多个词、大小写、变音符号和 LIKE 特殊字符。
- `SQLiteIndexStoreTests`：建库、批量 upsert、去重、搜索排序、根目录删除和失效路径删除。
- `FileScannerTests`：临时目录递归扫描、元数据、隐藏项目和不可遍历分支的容错。
- `RootPreferencesTests`：根目录规范化、重叠去重与持久化编码。
- 性能测试：生成 100,000 条合成记录，验证查询正确性并记录/限制热查询耗时。
- 构建验证：`swift test`、release build、`.app` 签名验证和 DMG 挂载内容检查。

FSEvents 与 SwiftUI 的端到端交互以手工验收为主，因为系统事件合并时序不适合做脆弱的单元测试；其路径归并/去抖逻辑拆成纯函数测试。

## Build and Deployment

- `Package.swift` 定义 `SwiftFindCore` library、`SwiftFind` executable 和测试 target。
- `scripts/build-app.sh` 运行 release build、创建 `dist/SwiftFind.app/Contents/{MacOS,Resources}`、生成 Info.plist、复制可执行文件并 ad-hoc 签名。
- `scripts/build-dmg.sh` 创建临时 staging 目录，将 `.app` 与 `/Applications` 符号链接放入其中，再通过 `hdiutil create` 生成压缩 DMG。
- `scripts/verify-dist.sh` 检查 bundle、签名、可执行架构，并只读挂载 DMG 验证内容。

DMG 适用于本地/团队试用。外部公开分发需要调用 `codesign --sign "Developer ID Application: ..."`，随后用 `notarytool` 提交并 `stapler` 装订；凭据不进入仓库。

## Architecture

```text
SwiftUI Views
    ↕ @MainActor AppModel
IndexCoordinator ── RootPreferences
    ├── FileScanner (background batches)
    ├── FileSystemWatcher (FSEvents + debounce)
    └── SQLiteIndexStore actor
            ↕
      Application Support/index.sqlite3
```

UI 只观察 `AppModel` 的不可变展示状态。耗时 I/O 由异步任务执行；所有 SQLite 句柄访问收敛到一个 actor，避免跨线程使用连接。扫描和事件更新都写入同一存储层，搜索结果带查询 generation，只有最新 generation 能更新界面。

## Rejected Options

- **Spotlight / NSMetadataQuery**：开发简单，但索引覆盖、排除规则、更新时机由系统控制，不能可靠体现“用户选择目录的可控即时索引”。未来可作为无自建索引模式。
- **Core Spotlight**：主要用于应用把自己的内容贡献给系统搜索，不适合任意文件系统爬取。
- **Electron/Tauri**：Tauri 较轻但仍增加 Rust/WebView 构建面；Electron 包体和内存成本与本应用目标不符。
- **纯内存数组 + JSON**：实现快，但百万路径的启动解析、内存和原子持久化不理想。
- **完整 FTS/trigram 自定义索引**：能改善任意子串查询，但首版会增加兼容性、迁移和写放大复杂度。先用 SQLite 扫描式包含查询建立性能基线。
- **LaunchAgent/特权 Helper**：能在 UI 退出后持续索引或扩大权限，但签名、安装和卸载复杂度不适合 MVP。
- **App Sandbox/Mac App Store**：需要安全作用域书签和更严格的目录访问模型；本轮目标是独立 DMG。

## Upgrade Path

1. 当真实索引超过约 500,000 条且子串查询持续超过 100 ms 时，引入持久 trigram 辅助表或经运行时检测启用 SQLite FTS5 trigram。
2. 需要后台常驻时，把 `IndexCoordinator` 与 SQLite 层迁移到 XPC service/LaunchAgent，UI 保持协议不变。
3. 面向外部分发时加入 Developer ID、notarization、Sparkle 更新和隐私说明。
4. 需要 Intel 覆盖时在完整 Xcode 工具链/CI 上构建并验证 arm64+x86_64 通用包。
5. 需要 Mac App Store 时改用 sandbox + security-scoped bookmarks，并重新评估全盘索引能力。
