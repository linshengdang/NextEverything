import SwiftFindCore
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchHeader

            if let warning = model.warningMessage {
                warningBanner(warning)
            }

            Divider()

            HStack(spacing: 0) {
                if model.isHistoryVisible {
                    SearchHistorySidebar(model: model)
                        .frame(width: 238)
                    Divider()
                }

                mainContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            statusBar
        }
        .frame(minWidth: 760, minHeight: 500)
        .onAppear {
            model.start()
            searchFocused = true
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    model.toggleHistory()
                } label: {
                    Label("临时查询记录", systemImage: "clock.arrow.circlepath")
                }
                .help("显示或隐藏本次运行的查询记录")

                Button {
                    model.revealSelected()
                } label: {
                    Label("在 Finder 中显示", systemImage: "folder")
                }
                .disabled(model.selectedID == nil)

                if #available(macOS 14.0, *) {
                    SettingsLink {
                        Label("索引设置", systemImage: "gearshape")
                    }
                } else {
                    Button {
                        model.showSettings()
                    } label: {
                        Label("索引设置", systemImage: "gearshape")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if let entry = model.selectedHistoryEntry {
            historyResults(entry)
        } else if model.roots.isEmpty {
            onboarding
        } else if let queryError = model.queryError {
            invalidQuery(queryError)
        } else if SearchQuery(model.queryText).isEmpty {
            searchPrompt
        } else if model.results.isEmpty && model.isSearching {
            searchingPrompt
        } else if model.results.isEmpty {
            noResults
        } else {
            SearchResultsView(model: model)
        }
    }

    private func historyResults(_ entry: SearchHistoryEntry) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                Text(entry.queryText)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(entry.results.count) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("返回当前查询") {
                    model.selectHistory(nil)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            Divider()

            if entry.results.isEmpty {
                noResults
            } else {
                SearchResultsView(model: model)
            }
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 14) {
            Image(systemName: "bolt.horizontal.circle.fill")
                .font(.system(size: 30))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            TextField("关键词、\\*.pdf 基础架构、基础架构\\*.pdf，或 regex:", text: $model.queryText)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .medium))
                .focused($searchFocused)
                .accessibilityLabel("搜索文件和文件夹")

            if !model.queryText.isEmpty {
                Button {
                    model.queryText = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private func warningBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button {
                model.clearWarning()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.12))
    }

    private var onboarding: some View {
        VStack(spacing: 18) {
            Image(systemName: "externaldrive.badge.plus")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.secondary)
            Text("选择要快速搜索的目录")
                .font(.title2.bold())
            Text("NextEveryThing 只在本机建立文件名索引，不读取文件内容，也不会上传路径。\n请在索引设置中勾选需要搜索的位置。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .lineSpacing(3)

            Button("打开索引设置") {
                model.showSettings()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }

    private var searchPrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.secondary)
            Text("输入关键词开始搜索")
                .font(.title3.weight(.semibold))
            Text("空格、AND、&&、并且表示联合匹配；支持基础架构\\*.pdf；真正正则请使用 regex: 前缀")
                .foregroundStyle(.secondary)
            Text("当前已索引 \(model.indexedCount.formatted()) 个项目")
                .font(.callout)
                .foregroundStyle(.tertiary)
        }
    }

    private var noResults: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.secondary)
            Text("没有匹配结果")
                .font(.title3.weight(.semibold))
            Text("尝试缩短关键词，或在设置中添加更多索引目录")
                .foregroundStyle(.secondary)
        }
    }

    private var searchingPrompt: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("正在查找首批结果…")
                .font(.title3.weight(.semibold))
            Text("找到后会立即显示，剩余结果继续加载")
                .foregroundStyle(.secondary)
        }
    }

    private func invalidQuery(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.magnifyingglass")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(.orange)
            Text("正则表达式需要修正")
                .font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            if model.isBusy {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("正在处理")
            } else {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(model.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
            if model.isSearching, let progress = model.searchProgress {
                ProgressView(value: progress.fractionCompleted)
                    .frame(width: 86)
                    .accessibilityLabel("查询进度")
                Text(progressText(progress))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !model.displayedResults.isEmpty {
                Text("显示 \(model.displayedResults.count) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("\(model.roots.count) 个索引目录")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private func progressText(_ progress: PartitionSearchProgress) -> String {
        let elapsed = durationText(progress.elapsedSeconds)
        let partitions = "分区 \(progress.searchedPartitions)/\(progress.totalPartitions)"
        if let remaining = progress.estimatedRemainingSeconds {
            return "\(partitions) · \(elapsed) · 预计还需 \(durationText(remaining))"
        }
        return "\(partitions) · \(elapsed)"
    }

    private func durationText(_ seconds: Double) -> String {
        if seconds < 1 {
            return "\(max(0, Int(seconds * 1_000)))ms"
        }
        return String(format: "%.1fs", seconds)
    }
}
