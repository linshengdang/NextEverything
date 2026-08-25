# Acceptance Criteria

## Automated Tests

1. `Config/VERSION` 为 `1.0.1`；打包后 Info.plist、app/dmg 名称一致。
2. 新 UserDefaults 为空时迁移旧 roots；新域已有值时不被旧值覆盖。
3. database resolver 在新库缺失时返回 legacy SwiftFind 路径，新库存在时优先新路径。
4. literal、多词 AND、folding 和 `%`/`_`/`\` 字面量旧测试通过。
5. `*.pdf`、`\*.pdf`、`*xxx*`、`report-?.pdf` 返回精确 glob 结果。
6. `regex:^report-[0-9]+\.pdf$` 返回正确结果；invalid regex 在执行前报告错误。
7. detail-none trigram expression 中每个 FTS token 恰好 3 个规范化字符，并且结果语义不回归。
8. schema v2 fixture 升级为 v3，items/root_state/checkpoint 不丢，FTS rebuild 可恢复。
9. regex 全表查询可取消，随后连接仍能执行 literal 查询。
10. IndexLocationCatalog 在注入 home/volumes/legacy roots 时产生稳定、去重列表；父 root 覆盖状态正确。
11. fast scanner 记录文件/目录和隐藏项，size/modifiedAt 为 nil，不遍历 package/symlink 后代。
12. 16,384 batch 与多根 deferred FTS rebuild 只触发一次 search-index preparation。
13. 100k/1m 合成 performance tests 通过；选择性 glob 查询 < 100 ms。
14. opt-in 当前 Mac release benchmark 扫描实际 configured roots，目标 ≤ 60 秒并打印阶段数据。
15. 常规全部 XCTest、OpenSpec validate、arm64、codesign、icon、DMG mount/Applications link 通过。

## Manual UI Checks

- 菜单栏、窗口、设置、Finder 和 DMG 均显示 MyEverything 与新图标，版本为 1.0.1。
- 设置页无需点“添加目录”即可看到整台 Mac、个人目录、常用目录、工作空间和卷；checkbox 可切换。
- 选择个人目录后，桌面/文稿/下载显示已包含且不重复勾选。
- 输入 `*.pdf`、`*xxx*`、`regex:` 有即时正确反馈；无效 regex 显示输入错误。
- 升级启动后原 Downloads/workspace roots 与旧索引仍存在。
- 冷建索引期间进度连续更新；完成后普通重启不再扫描。

## Completion Criteria

- 五项用户要求均有实现和测试证据。
- 当前 Mac benchmark 实测 ≤ 60 秒；若受权限/外部卷阻塞必须如实列出不满足项，不能勾选完成。
- `openspec instructions apply` 为 all_done。
- 生成可下载的 `dist/MyEverything-1.0.1.dmg` 和 SHA-256。
