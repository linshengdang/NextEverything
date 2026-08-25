import SwiftFindCore
import SwiftUI

struct SearchHistorySidebar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("临时查询", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
                Spacer()
                if !model.searchHistory.isEmpty {
                    Button("清空") {
                        model.clearHistory()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)

            Divider()

            ScrollView {
                LazyVStack(spacing: 5) {
                    historyButton(
                        title: "当前查询",
                        subtitle: model.queryText.isEmpty ? "等待输入" : model.queryText,
                        selected: !model.isViewingHistory
                    ) {
                        model.selectHistory(nil)
                    }

                    ForEach(model.searchHistory) { entry in
                        historyEntry(entry)
                    }
                }
                .padding(8)
            }

            Divider()
            Text("仅保存在本次运行中 · 最多 8 次")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(10)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func historyEntry(_ entry: SearchHistoryEntry) -> some View {
        HStack(spacing: 5) {
            historyButton(
                title: entry.queryText,
                subtitle: "\(entry.results.count) 条 · \(durationText(entry.durationSeconds)) · \(stateText(entry.state))",
                selected: model.selectedHistoryID == entry.id
            ) {
                model.selectHistory(entry.id)
            }

            Button {
                model.removeHistory(entry.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("移除此记录")
        }
    }

    private func historyButton(
        title: String,
        subtitle: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func durationText(_ seconds: Double) -> String {
        if seconds < 1 {
            return "\(Int(seconds * 1_000))ms"
        }
        return String(format: "%.1fs", seconds)
    }

    private func stateText(_ state: SearchHistoryState) -> String {
        switch state {
        case .completed: return "完成"
        case .cancelled: return "已停止"
        case .failed: return "失败"
        }
    }
}
