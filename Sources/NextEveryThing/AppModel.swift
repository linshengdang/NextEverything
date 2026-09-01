import AppKit
import Foundation
import OSLog
import ServiceManagement
import SwiftFindCore

@MainActor
final class AppModel: ObservableObject {
    @Published var queryText = "" {
        didSet {
            guard queryText != oldValue else { return }
            scheduleSearch()
        }
    }
    @Published var resultFilterText = "" {
        didSet {
            guard resultFilterText != oldValue else { return }
            updateResultFilter()
        }
    }
    @Published private(set) var results: [IndexedItem] = []
    @Published var selectedID: IndexedItem.ID?
    @Published private(set) var checkedIDs: Set<IndexedItem.ID> = []
    @Published private(set) var roots: [String]
    @Published private(set) var indexedCount = 0
    @Published private(set) var statusText = "正在准备索引…"
    @Published private(set) var isBusy = false
    @Published private(set) var isSearching = false
    @Published private(set) var isExporting = false
    @Published private(set) var searchProgress: PartitionSearchProgress?
    @Published private(set) var searchHistory: [SearchHistoryEntry] = []
    @Published var selectedHistoryID: SearchHistoryEntry.ID?
    @Published var isHistoryVisible = false
    @Published private(set) var queryError: String?
    @Published private(set) var resultFilterError: String?
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var launchAtLoginStatusText = "尚未启用"
    @Published private(set) var launchAtLoginRequiresApproval = false
    @Published var warningMessage: String?

    private let preferences: RootPreferences
    private let scanner = FileScanner()
    private let logger = Logger(subsystem: "com.local.nexteverything", category: "index")
    private var store: SQLiteIndexStore?
    private var searchStores: [SQLiteIndexStore] = []
    private var watcher: FileSystemWatcher?
    private var scanTasks: [String: Task<Void, Never>] = [:]
    private var scanGenerations: [String: Int] = [:]
    private var failedScanRoots = Set<String>()
    private var followUpScanRoots = Set<String>()
    private var pendingFullScanCheckpoints: [String: UInt64] = [:]
    private var completedFullScanCheckpoint: UInt64?
    private var searchTask: Task<Void, Never>?
    private var searchProgressTask: Task<Void, Never>?
    private var searchGeneration = 0
    private var searchHistoryBuffer = SearchHistoryBuffer()
    private var resultMatcher: IndexedItemMatcher?
    private var activeSearchText: String?
    private var activeSearchStartedAt: Date?
    private var pendingEvents: [FileSystemEvent] = []
    private var eventTask: Task<Void, Never>?
    private var started = false
    private var databaseError: String?
    private var isPreparingSearchIndex = false
    private var lastProcessedEventID: UInt64?
    private var excludedIndexPaths: [String] = []
    private let launchAtLoginConfiguredKey = "launchAtLoginConfigured"

    init(
        preferences: RootPreferences = RootPreferences(
            legacyDefaults: [
                UserDefaults(suiteName: "com.local.myeverything"),
                UserDefaults(suiteName: "com.local.swiftfind")
            ].compactMap { $0 }
        ),
        databasePath: String? = nil
    ) {
        self.preferences = preferences
        roots = preferences.load(defaultRoots: [FileManager.default.homeDirectoryForCurrentUser.path])

        do {
            let resolvedPath: String
            if let databasePath {
                resolvedPath = databasePath
            } else {
                let base = try FileManager.default.url(
                    for: .applicationSupportDirectory,
                    in: .userDomainMask,
                    appropriateFor: nil,
                    create: true
                )
                resolvedPath = try IndexStorage.databasePath(applicationSupportDirectory: base)
            }
            if resolvedPath != ":memory:" {
                excludedIndexPaths = [PathUtilities.normalizeRoot(
                    URL(fileURLWithPath: resolvedPath).deletingLastPathComponent().path
                )]
            }
            let writer = try SQLiteIndexStore(path: resolvedPath)
            store = writer
            if resolvedPath == ":memory:" {
                searchStores = [writer]
            } else {
                var readers: [SQLiteIndexStore] = []
                for _ in 0..<3 {
                    do {
                        readers.append(try SQLiteIndexStore(path: resolvedPath, readOnly: true))
                    } catch {
                        if readers.isEmpty {
                            warningMessage = "独立搜索连接不可用，已安全回退：\(error.localizedDescription)"
                        }
                        break
                    }
                }
                searchStores = readers.isEmpty ? [writer] : readers
            }
            statusText = roots.isEmpty ? "请选择要索引的目录" : "索引已就绪"
        } catch {
            databaseError = error.localizedDescription
            statusText = "索引数据库不可用"
            warningMessage = error.localizedDescription
        }
        refreshLaunchAtLoginStatus()
    }

    deinit {
        watcher?.stop()
        searchTask?.cancel()
        searchProgressTask?.cancel()
        eventTask?.cancel()
        scanTasks.values.forEach { $0.cancel() }
    }

    func start() {
        guard !started else { return }
        started = true
        guard store != nil else { return }
        configureLaunchAtLoginIfNeeded()

        Task {
            let rootsToScan: [String]
            do {
                try await store?.pruneRoots(
                    keeping: roots,
                    preserveCoveredDescendants: true
                )
                for excludedPath in excludedIndexPaths {
                    try await store?.removePathAndDescendants(excludedPath)
                }
                rootsToScan = try await store?.rootsNeedingReplacement(roots) ?? roots

                if await store?.searchIndexNeedsPreparation() == true,
                   (try await store?.count() ?? 0) >= 100_000 {
                    isPreparingSearchIndex = true
                    isBusy = true
                    statusText = "正在构建快速查询索引…"
                    _ = try await store?.prepareSearchIndexIfNeeded()
                    try await reloadSearchStores()
                    isPreparingSearchIndex = false
                }

                let storedEventID = try await store?.lastProcessedEventID()
                let needsFullScan = !rootsToScan.isEmpty
                let eventID = needsFullScan
                    ? FileSystemWatcher.currentEventID
                    : storedEventID ?? FileSystemWatcher.currentEventID
                lastProcessedEventID = eventID
                if storedEventID == nil || needsFullScan {
                    try await store?.saveProcessedEventID(eventID)
                }
                restartWatcher()
            } catch {
                isPreparingSearchIndex = false
                warningMessage = error.localizedDescription
                updateIdleStatus()
                return
            }
            await refreshCount()
            guard !roots.isEmpty else { return }
            for root in rootsToScan {
                reindex(root, resumeIfIncomplete: true)
            }
            updateIdleStatus()
        }
    }

    var indexLocations: [IndexLocation] {
        IndexLocationCatalog.locations(existingRoots: roots)
    }

    func isLocationSelected(_ path: String) -> Bool {
        PathUtilities.deepestContainingRoot(for: path, roots: roots) != nil
    }

    func isLocationExplicitlySelected(_ path: String) -> Bool {
        let normalized = PathUtilities.normalizeRoot(path)
        return roots.contains(normalized)
    }

    func coveringRoot(for path: String) -> String? {
        let normalized = PathUtilities.normalizeRoot(path)
        return roots.first {
            $0 != normalized && PathUtilities.isSameOrDescendant(normalized, of: $0)
        }
    }

    func setLocation(_ path: String, selected: Bool) {
        if selected {
            addRoot(path)
        } else if isLocationExplicitlySelected(path) {
            removeRoot(path)
        }
    }

    private func addRoot(_ path: String) {
        let normalized = PathUtilities.normalizeRoot(path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            warningMessage = "所选目录不存在或不可访问：\(normalized)"
            return
        }

        let oldRoots = roots
        let newRoots = RootSet.adding(normalized, to: oldRoots)
        guard newRoots != oldRoots else {
            warningMessage = "该目录已包含在现有索引范围中"
            return
        }

        roots = newRoots
        preferences.save(newRoots)
        restartWatcher()

        let removedRoots = oldRoots.filter { !newRoots.contains($0) }
        Task {
            if let store {
                for removed in removedRoots {
                    scanTasks[removed]?.cancel()
                    scanTasks[removed] = nil
                    try? await store.removeRoot(removed)
                }
            }
            reindex(normalized, resumeIfIncomplete: true)
        }
    }

    func removeRoot(_ root: String) {
        let normalized = PathUtilities.normalize(root)
        scanTasks[normalized]?.cancel()
        scanTasks[normalized] = nil
        followUpScanRoots.remove(normalized)
        pendingFullScanCheckpoints.removeValue(forKey: normalized)
        failedScanRoots.remove(normalized)
        roots = RootSet.removing(normalized, from: roots)
        preferences.save(roots)
        if roots.isEmpty {
            queryText = ""
        }
        restartWatcher()

        Task {
            do {
                try await store?.removeRoot(normalized)
                await refreshCount()
                refreshCurrentSearch()
            } catch {
                warningMessage = error.localizedDescription
            }
            updateIdleStatus()
        }
    }

    func reindexAll() {
        guard !roots.isEmpty else {
            warningMessage = "请先添加至少一个索引目录"
            return
        }
        for root in roots {
            reindex(root, forceRestart: true, resumeIfIncomplete: false)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        UserDefaults.standard.set(true, forKey: launchAtLoginConfiguredKey)
        launchAtLoginEnabled = enabled
        launchAtLoginStatusText = enabled ? "正在启用…" : "正在关闭…"
        launchAtLoginRequiresApproval = false

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let service = SMAppService.mainApp
                if enabled {
                    if service.status != .enabled && service.status != .requiresApproval {
                        try service.register()
                    }
                } else if service.status != .notRegistered {
                    try service.unregister()
                }
                self.refreshLaunchAtLoginStatus()
            } catch {
                self.refreshLaunchAtLoginStatus()
                self.launchAtLoginStatusText = "设置失败：\(error.localizedDescription)"
                self.warningMessage = "登录时自动启动设置失败：\(error.localizedDescription)"
            }
        }
    }

    func openLoginItemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func openSelected() {
        guard let item = selectedItem else { return }
        open(item)
    }

    func open(_ item: IndexedItem) {
        guard validateExists(item) else { return }
        if !NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) {
            warningMessage = "无法打开：\(item.path)"
        }
    }

    func revealSelected() {
        guard let item = selectedItem else { return }
        reveal(item)
    }

    func reveal(_ item: IndexedItem) {
        guard validateExists(item) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    func copySelectedPath() {
        guard let item = selectedItem else { return }
        copyPath(item)
    }

    func copyPath(_ item: IndexedItem) {
        guard validateExists(item) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.path, forType: .string)
        statusText = "已复制完整路径"
    }

    func exportSelectedFiles() {
        guard !isExporting else { return }
        let checkedSnapshot = checkedItems
        guard !checkedSnapshot.isEmpty else {
            warningMessage = "请至少勾选一个文件后再导出"
            return
        }
        let items = checkedSnapshot

        let panel = NSOpenPanel()
        panel.title = "选择导出目录"
        panel.prompt = "导出到此处"
        panel.message = "文件将直接导出到所选目录；重名时自动添加数字后缀，不会覆盖已有项目。"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        isExporting = true
        statusText = "正在导出 \(items.count.formatted()) 个文件…"
        Task { [weak self] in
            do {
                let report = try await FileExporter.export(items: items, to: destination)
                guard let self else { return }
                self.isExporting = false
                let unavailablePaths = Set(
                    report.failures.lazy
                        .filter { $0.kind == .sourceUnavailable }
                        .map(\.sourcePath)
                )
                self.reconcileMissingExportPaths(unavailablePaths)
                self.presentExportReport(report)
            } catch {
                guard let self else { return }
                self.isExporting = false
                self.warningMessage = error.localizedDescription
                self.statusText = "导出失败"
            }
        }
    }

    func showSettings() {
        if !NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
    }

    func clearWarning() {
        warningMessage = nil
    }

    var selectedHistoryEntry: SearchHistoryEntry? {
        searchHistory.first { $0.id == selectedHistoryID }
    }

    var baseDisplayedResults: [IndexedItem] {
        selectedHistoryEntry?.results ?? results
    }

    var displayedResults: [IndexedItem] {
        guard let resultMatcher else { return baseDisplayedResults }
        return resultMatcher.filter(baseDisplayedResults)
    }

    var checkedItems: [IndexedItem] {
        displayedResults.filter { checkedIDs.contains($0.id) }
    }

    var checkedFileCount: Int {
        checkedIDs.count
    }

    var allDisplayedFilesChecked: Bool {
        let fileIDs = displayedFileIDs
        return !fileIDs.isEmpty && fileIDs.isSubset(of: checkedIDs)
    }

    var hasCheckedDisplayedFiles: Bool {
        !checkedIDs.isEmpty
    }

    var canExportSelection: Bool {
        checkedFileCount > 0 && !isExporting
    }

    func isChecked(_ item: IndexedItem) -> Bool {
        checkedIDs.contains(item.id)
    }

    func setChecked(_ item: IndexedItem, isChecked: Bool) {
        guard !item.isDirectory else { return }
        if isChecked {
            checkedIDs.insert(item.id)
        } else {
            checkedIDs.remove(item.id)
        }
    }

    func selectAllDisplayedFiles() {
        checkedIDs = displayedFileIDs
    }

    func clearCheckedResults() {
        checkedIDs.removeAll()
    }

    private var displayedFileIDs: Set<IndexedItem.ID> {
        Set(displayedResults.lazy.filter { !$0.isDirectory }.map(\.id))
    }

    private func clearResultSelection() {
        selectedID = nil
        checkedIDs.removeAll()
    }

    var hasActiveResultFilter: Bool {
        !SearchQuery(resultFilterText).isEmpty || resultFilterError != nil
    }

    var isViewingHistory: Bool {
        selectedHistoryEntry != nil
    }

    func toggleHistory() {
        isHistoryVisible.toggle()
    }

    func selectHistory(_ id: SearchHistoryEntry.ID?) {
        clearResultFilter()
        selectedHistoryID = id
        clearResultSelection()
    }

    func removeHistory(_ id: SearchHistoryEntry.ID) {
        searchHistoryBuffer.remove(id: id)
        searchHistory = searchHistoryBuffer.entries
        if selectedHistoryID == id {
            clearResultFilter()
            selectedHistoryID = nil
            clearResultSelection()
        }
    }

    func clearHistory() {
        clearResultFilter()
        searchHistoryBuffer.removeAll()
        searchHistory = []
        selectedHistoryID = nil
        clearResultSelection()
    }

    private var selectedItem: IndexedItem? {
        guard let selectedID else { return nil }
        return displayedResults.first { $0.id == selectedID }
    }

    func clearResultFilter() {
        if resultFilterText.isEmpty {
            resultMatcher = nil
            resultFilterError = nil
            return
        }
        resultFilterText = ""
    }

    private func updateResultFilter() {
        let query = SearchQuery(resultFilterText)
        resultFilterError = query.validationError.map { "正则表达式无效：\($0)" }
        resultMatcher = query.isEmpty && query.validationError == nil
            ? nil
            : IndexedItemMatcher(query)
        reconcileSelection()
    }

    private func reconcileSelection() {
        guard selectedID != nil || !checkedIDs.isEmpty else { return }
        let visibleResults = displayedResults
        let visibleIDs = Set(visibleResults.map(\.id))
        if let selectedID, !visibleIDs.contains(selectedID) {
            self.selectedID = nil
        }

        let visibleFileIDs = Set(visibleResults.lazy.filter { !$0.isDirectory }.map(\.id))
        let reconciled = checkedIDs.intersection(visibleFileIDs)
        if reconciled != checkedIDs {
            checkedIDs = reconciled
        }
    }

    private func reconcileMissingExportPaths(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        Task {
            for path in paths {
                try? await store?.removePathAndDescendants(path)
            }
            await refreshCount()
            refreshCurrentSearch()
        }
    }

    private func presentExportReport(_ report: FileExportReport) {
        var summaryParts = ["成功 \(report.copiedCount.formatted())"]
        if report.collisionRenamedCount > 0 {
            summaryParts.append("重名改名 \(report.collisionRenamedCount.formatted())")
        }
        if report.skippedDirectoryCount > 0 {
            summaryParts.append("目录跳过 \(report.skippedDirectoryCount.formatted())")
        }
        if report.failedCount > 0 {
            summaryParts.append("失败 \(report.failedCount.formatted())")
        }

        let summary = "导出完成：" + summaryParts.joined(separator: "，")
        statusText = summary
        if let failure = report.failures.first {
            let name = URL(fileURLWithPath: failure.sourcePath).lastPathComponent
            warningMessage = "\(summary)。\(name)：\(failure.reason)"
        } else if report.skippedDirectoryCount > 0 {
            warningMessage = summary
        } else {
            warningMessage = nil
        }
    }

    @discardableResult
    private func reindex(
        _ rootPath: String,
        forceRestart: Bool = false,
        resumeIfIncomplete: Bool = true
    ) -> Bool {
        guard let store else { return false }
        let root = PathUtilities.normalize(rootPath)
        if let activeTask = scanTasks[root] {
            guard forceRestart else { return false }
            activeTask.cancel()
            scanTasks[root] = nil
            followUpScanRoots.remove(root)
        }
        let generation = (scanGenerations[root] ?? 0) + 1
        scanGenerations[root] = generation
        failedScanRoots.remove(root)
        isBusy = true
        if SearchQuery(queryText).isEmpty {
            statusText = "正在索引 \(URL(fileURLWithPath: root).lastPathComponent)…"
        }

        let task = Task { [weak self] in
            guard let self else { return }
            var scanSucceeded = false
            do {
                let databaseGeneration = try await store.beginReplacement(
                    for: root,
                    resumeIfIncomplete: resumeIfIncomplete
                )
                try await reloadSearchStores()
                guard try await store.prepareScanQueue(
                    for: root,
                    generation: databaseGeneration
                ) else { return }
                let report = try await scanner.scanQueued(
                    rootPath: root,
                    excludedPaths: excludedIndexPaths,
                    workerCount: 4,
                    claimDirectory: {
                        try await store.claimNextScanDirectory(
                            for: root,
                            generation: databaseGeneration
                        )
                    },
                    onBatch: { batch in
                        try await store.upsertReplacementBatch(
                            batch,
                            scanGeneration: databaseGeneration
                        )
                        if try await store.prepareSearchIndexIfNeeded() {
                            try await self.reloadSearchStores()
                            await self.searchIndexBecameReady()
                        }
                    },
                    completeDirectories: { completions in
                        try await store.completeScanDirectories(
                            for: root,
                            generation: databaseGeneration,
                            directories: completions
                        )
                    },
                    onMissingDirectory: { directory in
                        try await store.removePathAndDescendants(directory)
                    },
                    onProgress: { count in
                        await self.updateScanProgress(count, root: root, generation: generation)
                    }
                )
                try Task.checkCancellation()
                guard try await store.finishReplacement(
                    for: root,
                    generation: databaseGeneration,
                    prepareSearchIndex: false
                ) else { return }
                guard scanGenerations[root] == generation else { return }
                try await store.pruneRoots(keeping: roots)
                if report.skippedCount > 0 {
                    warningMessage = "索引完成，但有 \(report.skippedCount) 个项目因权限或读取错误被跳过"
                }
                failedScanRoots.remove(root)
                scanSucceeded = true
            } catch is CancellationError {
                return
            } catch {
                guard scanGenerations[root] == generation else { return }
                failedScanRoots.insert(root)
                warningMessage = error.localizedDescription
            }

            guard scanGenerations[root] == generation else { return }
            scanTasks[root] = nil
            if scanSucceeded, followUpScanRoots.remove(root) != nil {
                _ = reindex(root, resumeIfIncomplete: false)
                return
            }
            if scanSucceeded {
                await completeFullScanCheckpoint(for: root, store: store)
                await prepareSearchIndexAfterScansIfNeeded()
            }
            await refreshCount()
            refreshCurrentSearch()
            updateIdleStatus()
        }
        scanTasks[root] = task
        return true
    }

    private func completeFullScanCheckpoint(
        for root: String,
        store: SQLiteIndexStore
    ) async {
        if let checkpoint = pendingFullScanCheckpoints.removeValue(forKey: root) {
            completedFullScanCheckpoint = max(completedFullScanCheckpoint ?? 0, checkpoint)
        }
        guard pendingFullScanCheckpoints.isEmpty,
              let checkpoint = completedFullScanCheckpoint else { return }
        do {
            try await store.saveProcessedEventID(checkpoint)
            lastProcessedEventID = max(lastProcessedEventID ?? 0, checkpoint)
            completedFullScanCheckpoint = nil
        } catch {
            warningMessage = "文件变化游标保存失败：\(error.localizedDescription)"
        }
    }

    private func scheduleSearch() {
        clearResultFilter()
        archiveActiveSearchIfNeeded(state: .cancelled)
        searchTask?.cancel()
        searchTask = nil
        searchProgressTask?.cancel()
        searchProgressTask = nil
        searchGeneration += 1
        let generation = searchGeneration
        let query = SearchQuery(queryText)
        selectedHistoryID = nil
        clearResultSelection()
        results = []
        searchProgress = nil
        queryError = query.validationError.map { "正则表达式无效：\($0)" }

        guard !query.isEmpty else {
            isSearching = false
            updateIdleStatus()
            return
        }
        guard query.validationError == nil else {
            isSearching = false
            isBusy = false
            statusText = "请修正正则表达式"
            return
        }
        let readers = searchStores
        guard !readers.isEmpty else { return }

        isBusy = true
        isSearching = true
        statusText = "正在搜索…"
        searchTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 50_000_000)
                guard let self,
                      self.searchGeneration == generation,
                      SearchQuery(self.queryText) == query else { return }
                self.activeSearchText = query.originalText
                self.activeSearchStartedAt = Date()
                self.searchProgress = PartitionSearchProgress(
                    totalPartitions: self.roots.count,
                    searchedPartitions: 0,
                    completedPartitions: 0,
                    completedPages: 0,
                    resultCount: 0,
                    elapsedSeconds: 0,
                    estimatedRemainingSeconds: nil,
                    isFinished: false
                )
                self.startSearchProgressTicker(generation: generation)

                let outcome = try await PartitionSearchEngine.search(
                    roots: self.roots,
                    maximumConcurrency: readers.count,
                    fetchPage: { slot, rootPath, cursor, limit in
                        try await readers[slot].searchPage(
                            query,
                            rootPath: rootPath,
                            afterRowID: cursor,
                            limit: limit
                        )
                    },
                    onUpdate: { [weak self] update in
                        await self?.applySearchUpdate(
                            update,
                            generation: generation,
                            query: query
                        )
                    }
                )
                try Task.checkCancellation()
                guard self.searchGeneration == generation,
                      SearchQuery(self.queryText) == query else { return }
                self.results = outcome.results
                self.reconcileSelection()
                self.searchProgress = outcome.progress
                self.finishActiveSearch(
                    results: outcome.results,
                    durationSeconds: outcome.progress.elapsedSeconds,
                    state: .completed
                )
                self.isSearching = false
                self.searchTask = nil
                self.searchProgressTask?.cancel()
                self.searchProgressTask = nil
                self.updateIdleStatus()
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.searchGeneration == generation else { return }
                self.finishActiveSearch(
                    results: self.results,
                    durationSeconds: self.currentSearchDuration,
                    state: .failed
                )
                self.isSearching = false
                self.searchTask = nil
                self.searchProgressTask?.cancel()
                self.searchProgressTask = nil
                self.warningMessage = error.localizedDescription
                self.updateIdleStatus()
            }
        }
    }

    private func applySearchUpdate(
        _ update: PartitionSearchUpdate,
        generation: Int,
        query: SearchQuery
    ) {
        guard searchGeneration == generation,
              SearchQuery(queryText) == query else { return }
        results = update.results
        reconcileSelection()
        searchProgress = update.progress
        isBusy = !update.progress.isFinished
        statusText = update.progress.isFinished
            ? "找到 \(update.results.count.formatted()) 条"
            : "已显示 \(update.results.count.formatted()) 条，继续搜索…"
    }

    private func startSearchProgressTicker(generation: Int) {
        searchProgressTask?.cancel()
        searchProgressTask = Task { [weak self] in
            do {
                while true {
                    try await Task.sleep(nanoseconds: 250_000_000)
                    guard let self,
                          self.searchGeneration == generation,
                          self.isSearching,
                          let progress = self.searchProgress else { return }
                    self.searchProgress = progress.updatingElapsed(to: self.currentSearchDuration)
                }
            } catch {
                return
            }
        }
    }

    private var currentSearchDuration: Double {
        guard let activeSearchStartedAt else { return 0 }
        return max(0, Date().timeIntervalSince(activeSearchStartedAt))
    }

    private func archiveActiveSearchIfNeeded(state: SearchHistoryState) {
        guard activeSearchText != nil else { return }
        finishActiveSearch(
            results: results,
            durationSeconds: currentSearchDuration,
            state: state
        )
    }

    private func finishActiveSearch(
        results: [IndexedItem],
        durationSeconds: Double,
        state: SearchHistoryState
    ) {
        guard let activeSearchText else { return }
        _ = searchHistoryBuffer.record(
            queryText: activeSearchText,
            results: results,
            durationSeconds: durationSeconds,
            state: state
        )
        searchHistory = searchHistoryBuffer.entries
        reconcileSelection()
        self.activeSearchText = nil
        activeSearchStartedAt = nil
    }

    private func updateScanProgress(_ count: Int, root: String, generation: Int) {
        guard scanGenerations[root] == generation else { return }
        guard SearchQuery(queryText).isEmpty else { return }
        statusText = "正在索引 \(URL(fileURLWithPath: root).lastPathComponent) · \(count.formatted()) 项"
    }

    private func refreshCurrentSearch() {
        guard !SearchQuery(queryText).isEmpty else { return }
        scheduleSearch()
    }

    private func refreshCount() async {
        do {
            indexedCount = try await store?.count() ?? 0
        } catch {
            warningMessage = error.localizedDescription
        }
    }

    private func prepareSearchIndexAfterScansIfNeeded() async {
        guard scanTasks.isEmpty,
              let store,
              await store.searchIndexNeedsPreparation() else { return }
        isPreparingSearchIndex = true
        isBusy = true
        if SearchQuery(queryText).isEmpty {
            statusText = "正在完成搜索索引…"
        }
        do {
            try await store.prepareSearchIndex()
            try await reloadSearchStores()
        } catch {
            warningMessage = error.localizedDescription
        }
        isPreparingSearchIndex = false
    }

    private func searchIndexBecameReady() {
        isPreparingSearchIndex = false
        refreshCurrentSearch()
    }

    private func reloadSearchStores() async throws {
        for reader in searchStores {
            try await reader.reloadSearchIndexState()
        }
    }

    private func updateIdleStatus() {
        if let databaseError {
            isBusy = false
            statusText = "索引数据库不可用：\(databaseError)"
        } else if !SearchQuery(queryText).isEmpty {
            if queryError != nil {
                isBusy = false
                statusText = "请修正正则表达式"
            } else if isSearching {
                isBusy = true
                statusText = results.isEmpty
                    ? "正在搜索…"
                    : "已显示 \(results.count.formatted()) 条，继续搜索…"
            } else if !scanTasks.isEmpty || isPreparingSearchIndex {
                isBusy = true
                statusText = "已显示 \(results.count.formatted()) 条 · 后台索引中"
            } else {
                isBusy = false
                statusText = "找到 \(results.count.formatted()) 条"
            }
        } else if isPreparingSearchIndex {
            isBusy = true
            statusText = "正在优化搜索索引，首次升级需要一些时间…"
        } else if !scanTasks.isEmpty {
            isBusy = true
        } else if !failedScanRoots.isEmpty {
            isBusy = false
            let names = failedScanRoots
                .map { URL(fileURLWithPath: $0).lastPathComponent }
                .sorted()
                .joined(separator: "、")
            statusText = "索引未完成：\(names)，可重新索引"
        } else if roots.isEmpty {
            isBusy = false
            statusText = "请选择要索引的目录"
        } else {
            isBusy = false
            statusText = "索引已就绪 · \(indexedCount.formatted()) 项"
        }
    }

    private func configureLaunchAtLoginIfNeeded() {
        guard Bundle.main.bundleURL.pathExtension.lowercased() == "app",
              UserDefaults.standard.object(forKey: launchAtLoginConfiguredKey) == nil else {
            refreshLaunchAtLoginStatus()
            return
        }
        UserDefaults.standard.set(true, forKey: launchAtLoginConfiguredKey)
        setLaunchAtLogin(true)
    }

    private func refreshLaunchAtLoginStatus() {
        switch SMAppService.mainApp.status {
        case .notRegistered:
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
            launchAtLoginStatusText = "尚未启用"
        case .enabled:
            launchAtLoginEnabled = true
            launchAtLoginRequiresApproval = false
            launchAtLoginStatusText = "已启用，将在登录后自动运行"
        case .requiresApproval:
            launchAtLoginEnabled = true
            launchAtLoginRequiresApproval = true
            launchAtLoginStatusText = "需要在系统设置的“登录项”中允许"
        case .notFound:
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
            launchAtLoginStatusText = "系统未找到应用登录项"
        @unknown default:
            launchAtLoginEnabled = false
            launchAtLoginRequiresApproval = false
            launchAtLoginStatusText = "登录项状态未知"
        }
    }

    private func validateExists(_ item: IndexedItem) -> Bool {
        guard FileManager.default.fileExists(atPath: item.path) else {
            warningMessage = "项目已不存在，已从索引中移除：\(item.path)"
            Task {
                try? await store?.removePathAndDescendants(item.path)
                await refreshCount()
                refreshCurrentSearch()
            }
            return false
        }
        return true
    }

    private func restartWatcher() {
        watcher?.stop()
        watcher = nil
        guard !roots.isEmpty else { return }

        let sinceWhen = lastProcessedEventID ?? FileSystemWatcher.currentEventID
        let newWatcher = FileSystemWatcher(paths: roots, sinceWhen: sinceWhen) { [weak self] events in
            Task { @MainActor [weak self] in
                self?.receive(events)
            }
        }
        do {
            try newWatcher.start()
            watcher = newWatcher
        } catch {
            warningMessage = "文件变化监听未启动，可使用手动重新索引：\(error.localizedDescription)"
        }
    }

    private func receive(_ events: [FileSystemEvent]) {
        logger.debug("Received \(events.count, privacy: .public) file-system event(s)")
        for event in events {
            let isInsideRoot = PathUtilities.deepestContainingRoot(for: event.path, roots: roots) != nil
            logger.debug(
                "Event flags=\(event.flags, privacy: .public), pathLength=\(event.path.count, privacy: .public), insideRoot=\(isInsideRoot, privacy: .public)"
            )
        }
        let containsRelevantEvent = events.contains { event in
            !excludedIndexPaths.contains {
                PathUtilities.isSameOrDescendant(event.path, of: $0)
            }
        }
        guard containsRelevantEvent else {
            if let checkpoint = events.map(\.eventID).max() {
                lastProcessedEventID = max(lastProcessedEventID ?? 0, checkpoint)
            }
            return
        }
        pendingEvents.append(contentsOf: events)
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 350_000_000)
                guard let self else { return }
                let events = self.pendingEvents
                self.pendingEvents.removeAll(keepingCapacity: true)
                let checkpoint = events.map(\.eventID).max()
                await self.applyEventPlan(
                    EventCoalescer.coalesce(
                        events,
                        roots: self.roots,
                        excludedPaths: self.excludedIndexPaths
                    ),
                    through: checkpoint
                )
            } catch {
                return
            }
        }
    }

    private func applyEventPlan(
        _ plan: FileSystemEventPlan,
        through checkpoint: UInt64?
    ) async {
        logger.debug(
            "Applying event plan: \(plan.fullScanRoots.count, privacy: .public) full scan(s), \(plan.changedPaths.count, privacy: .public) path calibration(s)"
        )
        guard let store else { return }
        var appliedSuccessfully = true
        for root in plan.fullScanRoots {
            if let checkpoint, checkpoint > 0 {
                pendingFullScanCheckpoints[root] = max(
                    pendingFullScanCheckpoints[root] ?? 0,
                    checkpoint
                )
            }
            if scanTasks[root] != nil {
                followUpScanRoots.insert(root)
            } else {
                _ = reindex(root, resumeIfIncomplete: false)
            }
        }

        for path in plan.changedPaths {
            guard let root = PathUtilities.deepestContainingRoot(for: path, roots: roots),
                  !plan.fullScanRoots.contains(root) else { continue }
            do {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) {
                    if isDirectory.boolValue {
                        try await store.removePathAndDescendants(path)
                        _ = try await scanner.scan(
                            rootPath: path,
                            indexedRootPath: root,
                            excludedPaths: excludedIndexPaths,
                            onBatch: { batch in try await store.upsert(batch) }
                        )
                    } else {
                        try await store.upsert([IndexedItem.read(from: URL(fileURLWithPath: path), rootPath: root)])
                    }
                } else {
                    try await store.removePathAndDescendants(path)
                }
            } catch is CancellationError {
                return
            } catch {
                appliedSuccessfully = false
                warningMessage = "文件变化校准失败：\(error.localizedDescription)"
            }
        }
        if appliedSuccessfully,
           plan.fullScanRoots.isEmpty,
           let checkpoint,
           checkpoint > 0 {
            do {
                try await store.saveProcessedEventID(checkpoint)
                lastProcessedEventID = max(lastProcessedEventID ?? 0, checkpoint)
            } catch {
                warningMessage = "文件变化游标保存失败：\(error.localizedDescription)"
            }
        }
        await refreshCount()
        refreshCurrentSearch()
        updateIdleStatus()
    }
}
