# Acceptance Criteria

## Automated Tests

1. Config/VERSION 恰为 1.0.2。
2. RootPreferences 按 NextEveryThing 新值 → MyEverything → SwiftFind 的优先级加载，显式空数组不被覆盖。
3. IndexStorage 按 NextEveryThing → MyEverything → SwiftFind 返回路径，全新安装创建 NextEveryThing 目录。
4. 原有 literal/glob/regex、scanner、SQLite migration、FSEvents 测试全部通过。
5. Package 只产生 `NextEveryThing` executable；发行输入除内部 Core/legacy 常量外没有 MyEverything 用户可见残留。
6. app plist 显示 NextEveryThing、1.0.2、com.local.nexteverything 和 NextEveryThing icon。
7. codesign、arm64、DMG mount、NextEveryThing.app 和 Applications link 验证通过。

## Manual UI Checks

- 窗口、设置和菜单继续显示已有搜索与索引位置 UI。
- About/应用信息显示 NextEveryThing 1.0.2 和当前新图标。
- `*.pdf` 与 `regex:` 输入提示不回退。

## Completion Criteria

- OpenSpec tasks 全部勾选。
- 常规 XCTest 全部通过。
- `dist/NextEveryThing-1.0.2.dmg` 存在并给出 SHA-256。
- 不启动或修改真实旧数据库即可完成静态发行验证。
