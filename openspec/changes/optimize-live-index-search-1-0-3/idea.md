# Idea

## Rough Idea

修复 NextEveryThing 总是显示“正在索引 danglinsheng”的问题，继续提速建索引，让新增文件自动进入索引，并支持登录后自动运行。查询需要显著缩短首批结果等待时间，有结果先显示，再持续追加。

## Initial Goal

发布 NextEveryThing 1.0.3：扫描不会被旧 FSEvents 或数据库自身写入反复重启；未完成扫描可复用相同 generation；应用可配置登录自启；新建/重命名/删除自动校准；搜索以小页流式更新最多 500 条结果。

## Known Constraints

- 当前真实进程已运行 41 分钟，Home root_state 仍为 scanning，generation 从 1 变为 2。
- 数据库位于被监听的 Home 内，必须排除 DB/WAL/SHM 所在目录的扫描与事件。
- 当前 SQL 全局排序后一次返回 500 条，首批结果被排序和全表回退阻塞。
- 保持 SwiftUI + SwiftFindCore + SQLite/FSEvents，无网络、无内容读取。
- 版本按规则从 1.0.2 升到 1.0.3。
