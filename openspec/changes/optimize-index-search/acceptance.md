# Acceptance Criteria

## Automated Tests

1. v1 文件数据库迁移到 v2 后，原 item 数量、字段、root ready 状态保持不变。
2. 未 ready 的 FTS 可 rebuild；再次调用为 no-op，关闭重开后搜索仍命中。
3. ≥3 字符查询报告使用 trigram 快速路径；1–2 字符查询报告回退路径。
4. trigram 搜索通过既有 AND/folding、LIKE 特殊字符、排名和 limit 用例。
5. 100k 合成记录预热查询命中正确且耗时 < 100 ms；测试输出实际毫秒值。
6. begin replacement 后旧记录仍在；当前 generation 完成后 stale 被删除、新记录保留且 root ready。
7. 旧 generation 不能完成或删除新 generation 数据；中断状态会出现在 roots-needing-scan 中。
8. 相同路径/normalized path 的 generation 更新不会制造重复 FTS 文档。
9. 取消正在执行的宽泛搜索返回 CancellationError，随后正常查询仍成功。
10. FileScanner 默认/显式批次、隐藏项目、元数据、symlink 边界和原 root 测试全部通过。
11. FileSystemEvent 保留 event ID；普通 rename 不要求全根扫描，dropped/wrapped/must-scan/root-change 仍要求。
12. last FSEvent ID 可持久化、重开读取且只允许单调前进。
13. schema validate、OpenSpec apply instructions、全部 Swift tests、app build、codesign、arm64 和 DMG mount 校验通过。

## Manual UI Checks

- 普通启动 ready 索引时状态很快进入“索引已就绪”，不显示从 0 开始的全量索引进度。
- 首次 v1→v2 时状态栏显示正在优化搜索索引，窗口仍可移动和响应。
- 连续快速输入时不闪回旧关键词结果；≥3 字符搜索主观即时。
- 新建、改名、移动、删除测试文件后结果局部更新，普通 rename 不触发整个根的长时间扫描。
- 设置页手动“重新索引”期间旧搜索结果仍可见，完成后 stale 路径消失。

## Completion Criteria

- 所有自动测试和分发验证通过。
- 性能 SQL 不再对 ≥3 字符查询执行 `SCAN items` 作为候选发现步骤。
- 旧用户数据可原地迁移且任务中没有清库操作。
- OpenSpec tasks 全部勾选并复核 spec/design/acceptance。
- 新的 `SwiftFind-0.1.0.dmg` 已生成并给出 SHA-256。

## Recorded Performance

- 旧版真实 1,162,896 行冷 LIKE 查询：2.25–3.57 秒。
- 优化版 100,000 行 debug bulk 建索引：约 3–4 秒；trigram 预热查询：约 0.18 ms。
- 优化版 1,000,000 行 release bulk 建索引（含 FTS rebuild）：38.15 秒；trigram 预热查询：0.34 ms。
