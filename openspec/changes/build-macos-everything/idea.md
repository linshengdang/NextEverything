# Idea

## Rough Idea

开发一个受 Windows Everything 启发的 macOS 原生桌面应用，让 MacBook 用户能够通过输入文件名，以很低的交互延迟在本地快速找到文件和文件夹，并以 DMG 形式安装。

## Initial Goal

交付一个可运行、可测试、可打包的 macOS MVP：应用为用户选择的目录建立本地文件名索引，提供即时搜索与常用文件操作，并持续感知文件系统变化。

## Known Constraints

- 使用 OpenSpec 的发现优先范式推进，先完成规划工件，再实现。
- 目标平台是 macOS/MacBook，最终产物必须包含 DMG。
- 核心价值是接近 Everything 的搜索效率和响应速度，而不是文件内容搜索。
- 当前开发机为 Apple Silicon，具备 Swift 6 与 OpenSpec 1.3.1。
- 未提供 Apple Developer 签名身份，因此本轮先产出本地可安装的 ad-hoc 签名 DMG；Developer ID 签名和 Apple 公证留作正式分发步骤。
