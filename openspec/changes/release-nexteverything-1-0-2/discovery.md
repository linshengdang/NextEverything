# Discovery

## Inferred Requirements

- 所有用户可见和发行级名称必须精确使用 `NextEveryThing` 的大小写。
- 新 bundle identifier 使用 `com.local.nexteverything`。
- 版本号按既定规则更新到 1.0.2。
- 已安装过 MyEverything 或更早 SwiftFind 的用户不能丢失目录选择和索引。
- 原有图标视觉不变，但资源文件名改为 NextEveryThing。

## Missing Decisions

- 用户未指定是否重做图标视觉；默认只更新资源名，不重新设计图案。
- 用户未指定是否重命名内部 `SwiftFindCore`；内部模块不出现在产品 UI，默认保留以减少无收益改动。
- workspace 文件夹当前由会话管理，默认不移动物理目录。

## Recommended Defaults

- 数据库选择优先级：NextEveryThing → MyEverything → SwiftFind，找到旧库时原位复用。
- 偏好迁移优先级：NextEveryThing 新域 → MyEverything → SwiftFind。
- 继续生成 arm64、ad-hoc 签名、未公证的绿色 DMG。

## Must-Have

- Package/executable/app scene/plist/icon/scripts/DMG/README 全部改名。
- Config/VERSION 更新为 1.0.2，包内版本和 DMG 文件名自动一致。
- 增加 MyEverything 与 SwiftFind 双重升级兼容测试。
- 全量 XCTest、签名、plist、DMG 挂载检查通过。

## Nice-to-Have

- 构建验证脚本扫描旧发行名称残留。
- OpenSpec review 记录最终 SHA-256。

## Out of Scope

- 搜索或索引架构再次改写。
- 修改上个版本已如实记录的真实全量冷建性能结论。
- Intel、公证、自动更新。
- 重命名内部 SwiftFindCore 或当前 workspace 目录。

## Questions for User

无需阻塞问题；名称大小写已明确，其他低风险决策采用上述默认值。
