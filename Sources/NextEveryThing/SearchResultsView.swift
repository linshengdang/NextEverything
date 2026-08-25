import SwiftFindCore
import SwiftUI

struct SearchResultsView: View {
    @ObservedObject var model: AppModel
    @FocusState private var resultFilterFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            resultFilterBar
            Divider()

            if model.displayedResults.isEmpty && model.hasActiveResultFilter {
                filteredEmptyState
            } else {
                resultsTable
            }
        }
    }

    private var resultFilterBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(.secondary)
                TextField(
                    "在当前结果中查找：关键词、\\*.pdf 基础架构，或 regex:",
                    text: $model.resultFilterText
                )
                .textFieldStyle(.plain)
                .focused($resultFilterFocused)
                .accessibilityLabel("在当前结果中筛选")

                Text("\(model.displayedResults.count)/\(model.baseDisplayedResults.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Button {
                    resultFilterFocused = true
                } label: {
                    Label("查找", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("f", modifiers: .command)
                .help("聚焦结果筛选（Command-F）")

                if !model.resultFilterText.isEmpty {
                    Button {
                        model.clearResultFilter()
                        resultFilterFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除结果筛选")
                }
            }

            if let error = model.resultFilterError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private var filteredEmptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text(model.resultFilterError == nil ? "当前结果中没有匹配项" : "请修正筛选表达式")
                .font(.title3.weight(.semibold))
            Text("筛选只作用于当前已显示的 \(model.baseDisplayedResults.count) 条结果")
                .foregroundStyle(.secondary)
            Button("清除筛选") {
                model.clearResultFilter()
                resultFilterFocused = true
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultsTable: some View {
        Table(model.displayedResults, selection: $model.selectedID) {
            TableColumn("名称") { item in
                HStack(spacing: 8) {
                    Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                        .foregroundStyle(item.isDirectory ? Color.accentColor : Color.secondary)
                        .frame(width: 18)
                    Text(item.name)
                        .lineLimit(1)
                }
            }
            .width(min: 180, ideal: 260)

            TableColumn("所在目录") { item in
                Text(item.parentPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(item.parentPath)
            }
            .width(min: 220, ideal: 360)

            TableColumn("类型") { item in
                Text(item.isDirectory ? "文件夹" : itemType(item))
                    .foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 90, max: 120)

            TableColumn("大小") { item in
                Text(sizeText(item))
                    .foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 80, max: 110)

            TableColumn("修改时间") { item in
                Text(dateText(item.modifiedAt))
                    .foregroundStyle(.secondary)
            }
            .width(min: 120, ideal: 140, max: 170)
        }
        .contextMenu(forSelectionType: IndexedItem.ID.self) { selection in
            if let item = selectedItem(in: selection) {
                Button("打开") { model.open(item) }
                Button("在 Finder 中显示") { model.reveal(item) }
                Divider()
                Button("复制完整路径") { model.copyPath(item) }
            }
        } primaryAction: { selection in
            if let item = selectedItem(in: selection) {
                model.open(item)
            }
        }
    }

    private func selectedItem(in selection: Set<IndexedItem.ID>) -> IndexedItem? {
        guard let id = selection.first else { return nil }
        return model.displayedResults.first { $0.id == id }
    }

    private func itemType(_ item: IndexedItem) -> String {
        let pathExtension = URL(fileURLWithPath: item.path).pathExtension
        return pathExtension.isEmpty ? "文件" : pathExtension.uppercased() + " 文件"
    }

    private func sizeText(_ item: IndexedItem) -> String {
        guard let size = item.size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private func dateText(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .numeric, time: .shortened)
    }
}
