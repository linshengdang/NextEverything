# Acceptance Criteria

## Automated Tests

以下测试必须由 `swift test` 通过：

1. 查询解析去除首尾空白、合并连续空白并得到多个 AND term。
2. 查询规范化对大小写和常见变音符号不敏感。
3. `%`、`_`、`\` 被转换为 LIKE 字面量，不扩大匹配范围。
4. 根路径规范化消除尾斜杠和 `.`/`..`。
5. 添加重复、父目录或子目录时得到最小且无重叠的根集合，并尊重路径组件边界。
6. 临时 SQLite 数据库创建 schema 并可重新打开。
7. 批量 upsert 同一路径不会产生重复记录，更新后的元数据可读。
8. 搜索实现多 term AND、名称/路径包含与大小写/变音符号不敏感匹配。
9. 搜索把 LIKE 特殊字符视为普通字符。
10. 排序满足 exact name > name prefix > name contains/path contains，且 limit 生效。
11. 按根删除不影响其他根记录。
12. 按路径删除同时移除其后代，但不误删同前缀的兄弟路径。
13. 空查询直接返回空结果。
14. scanner 递归产生文件夹和文件记录，字段与根路径正确。
15. scanner 不跟随符号链接目录越出根范围。
16. event coalescer 去重路径并在父路径出现时移除冗余后代。
17. event coalescer 对 rename/dropped/wrapped/root-change/must-scan 标志要求全根重建。
18. 100,000 条合成记录上的热查询结果正确，并在开发机或 CI 上低于 500 ms 宽松阈值；测试输出实际耗时。

以下分发检查必须通过：

```bash
swift test
./scripts/build-app.sh
./scripts/build-dmg.sh
./scripts/verify-dist.sh
```

- `plutil -lint dist/SwiftFind.app/Contents/Info.plist` 成功。
- `codesign --verify --deep --strict dist/SwiftFind.app` 成功。
- bundle 中的 Mach-O 可执行文件架构与构建请求一致。
- DMG 可以只读挂载，并包含 `SwiftFind.app` 与 `Applications` 链接。

## Manual UI Checks

1. 首次启动没有自动扫描目录；空状态准确说明本地索引与两个添加入口。
2. 点击“添加个人目录”后 UI 不冻结，状态展示扫描路径和递增计数。
3. 在测试根中新建一个唯一命名文件，完成事件去抖后无需手动重建即可搜到。
4. 重命名和删除该文件后，旧名称不再返回，新名称能被找到。
5. 快速连续输入时不会闪回前一个查询的结果。
6. 输入大小写不同、带/不带变音符号及包含 `%_\` 的真实文件名时匹配符合 spec。
7. 表格能通过键盘选择；Return/双击打开，Finder 显示和复制路径有效。
8. 删除搜索结果对应的真实文件后再操作，应用只显示非阻塞告警且不会崩溃。
9. 设置页能添加/移除根并重新索引；重启应用后根配置和已有索引仍存在。
10. 浅色与深色模式下主要文本、选择和状态均清晰，窗口缩放不会遮住核心操作。
11. 从 DMG 拖入 Applications 后应用能够启动；未公证构建的限制与处理方式与 README 一致。

## Completion Criteria

- OpenSpec 的 idea、discovery、requirement、technology-selection、spec、design、acceptance 和 tasks 工件均完成，schema 验证通过，apply 状态完成。
- 所有 tasks 勾选完成，或明确标记为后续且不属于 Must-Have；不得静默遗漏。
- 项目不读取文件内容、不包含联网实现、不执行破坏性文件操作。
- 所有自动化测试和分发验证通过，测试输出记录在交付说明中。
- `dist/SwiftFind.app` 与版本化 `.dmg` 实际存在。
- 应用完成至少一次真实临时目录的索引、搜索和 FSEvents 增删改手工验证。
- 已知限制被记录，尤其是 ad-hoc 签名/未公证、受保护目录访问和超大索引子串性能。
