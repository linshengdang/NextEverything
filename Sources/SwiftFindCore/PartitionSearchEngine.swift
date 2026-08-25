import Foundation

public struct PartitionSearchProgress: Equatable, Sendable {
    public let totalPartitions: Int
    public let searchedPartitions: Int
    public let completedPartitions: Int
    public let completedPages: Int
    public let resultCount: Int
    public let elapsedSeconds: Double
    public let estimatedRemainingSeconds: Double?
    public let isFinished: Bool

    public init(
        totalPartitions: Int,
        searchedPartitions: Int,
        completedPartitions: Int,
        completedPages: Int,
        resultCount: Int,
        elapsedSeconds: Double,
        estimatedRemainingSeconds: Double?,
        isFinished: Bool
    ) {
        self.totalPartitions = totalPartitions
        self.searchedPartitions = searchedPartitions
        self.completedPartitions = completedPartitions
        self.completedPages = completedPages
        self.resultCount = resultCount
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.estimatedRemainingSeconds = estimatedRemainingSeconds.map { max(0, $0) }
        self.isFinished = isFinished
    }

    public var fractionCompleted: Double {
        guard totalPartitions > 0 else { return isFinished ? 1 : 0 }
        if isFinished { return 1 }
        let searched = Double(min(searchedPartitions, totalPartitions)) / Double(totalPartitions)
        let completed = Double(min(completedPartitions, totalPartitions)) / Double(totalPartitions)
        let resultFill = Double(min(resultCount, 500)) / 500
        return min(0.99, searched * 0.5 + completed * 0.35 + resultFill * 0.15)
    }

    public func updatingElapsed(to elapsedSeconds: Double) -> PartitionSearchProgress {
        PartitionSearchProgress(
            totalPartitions: totalPartitions,
            searchedPartitions: searchedPartitions,
            completedPartitions: completedPartitions,
            completedPages: completedPages,
            resultCount: resultCount,
            elapsedSeconds: elapsedSeconds,
            estimatedRemainingSeconds: estimatedRemainingSeconds,
            isFinished: isFinished
        )
    }
}

public struct PartitionSearchUpdate: Equatable, Sendable {
    public let results: [IndexedItem]
    public let progress: PartitionSearchProgress

    public init(results: [IndexedItem], progress: PartitionSearchProgress) {
        self.results = results
        self.progress = progress
    }
}

public struct PartitionSearchOutcome: Equatable, Sendable {
    public let results: [IndexedItem]
    public let progress: PartitionSearchProgress

    public init(results: [IndexedItem], progress: PartitionSearchProgress) {
        self.results = results
        self.progress = progress
    }
}

public enum PartitionSearchEngine {
    private struct PartitionState: Sendable {
        let root: String
        var cursor: Int64?
        var hasMore = true
    }

    private struct Response: Sendable {
        let slot: Int
        let partitionIndex: Int
        let page: SearchPage
        let durationSeconds: Double
    }

    public static func search(
        roots: [String],
        maximumConcurrency: Int = 3,
        resultLimit: Int = 500,
        initialPageLimit: Int = 40,
        continuationPageLimit: Int = 100,
        fetchPage: @escaping @Sendable (
            _ readerSlot: Int,
            _ rootPath: String,
            _ cursor: Int64?,
            _ limit: Int
        ) async throws -> SearchPage,
        onUpdate: @escaping @Sendable (PartitionSearchUpdate) async -> Void = { _ in }
    ) async throws -> PartitionSearchOutcome {
        let normalizedRoots = RootSet.minimal(roots)
        let safeResultLimit = max(1, min(resultLimit, 500))
        let safeInitialLimit = max(1, min(initialPageLimit, 40))
        let safeContinuationLimit = max(1, min(continuationPageLimit, 100))
        let safeConcurrency = max(1, min(maximumConcurrency, 3, normalizedRoots.count))
        let start = ContinuousClock.now

        guard !normalizedRoots.isEmpty else {
            let progress = PartitionSearchProgress(
                totalPartitions: 0,
                searchedPartitions: 0,
                completedPartitions: 0,
                completedPages: 0,
                resultCount: 0,
                elapsedSeconds: 0,
                estimatedRemainingSeconds: nil,
                isFinished: true
            )
            return PartitionSearchOutcome(results: [], progress: progress)
        }

        var states = normalizedRoots.map {
            PartitionState(root: $0, cursor: nil, hasMore: true)
        }
        var searchedPartitions = Set<Int>()
        var completedPartitions = Set<Int>()
        var completedPages = 0
        var durationSamples: [Double] = []
        durationSamples.reserveCapacity(normalizedRoots.count * 2)
        var results: [IndexedItem] = []
        results.reserveCapacity(safeResultLimit)
        var seenPaths = Set<IndexedItem.ID>()
        var round = 0

        while results.count < safeResultLimit {
            try Task.checkCancellation()
            let active = states.indices.filter { states[$0].hasMore }
            guard !active.isEmpty else { break }
            let pageLimit = round == 0
                ? safeInitialLimit
                : min(safeContinuationLimit, safeResultLimit - results.count)
            var nextPendingOffset = 0

            try await withThrowingTaskGroup(of: Response.self) { group in
                let initialCount = min(safeConcurrency, active.count)
                for slot in 0..<initialCount {
                    let partitionIndex = active[nextPendingOffset]
                    nextPendingOffset += 1
                    let state = states[partitionIndex]
                    group.addTask {
                        let pageStart = ContinuousClock.now
                        let page = try await fetchPage(
                            slot,
                            state.root,
                            state.cursor,
                            pageLimit
                        )
                        return Response(
                            slot: slot,
                            partitionIndex: partitionIndex,
                            page: page,
                            durationSeconds: seconds(ContinuousClock.now - pageStart)
                        )
                    }
                }

                while let response = try await group.next() {
                    try Task.checkCancellation()
                    let partitionIndex = response.partitionIndex
                    searchedPartitions.insert(partitionIndex)
                    completedPages += 1
                    durationSamples.append(max(0, response.durationSeconds))
                    states[partitionIndex].cursor = response.page.nextRowID
                    states[partitionIndex].hasMore = response.page.hasMore
                        && response.page.nextRowID != nil
                    if !states[partitionIndex].hasMore {
                        completedPartitions.insert(partitionIndex)
                    }
                    for item in response.page.items
                        where results.count < safeResultLimit
                            && seenPaths.insert(item.id).inserted {
                        results.append(item)
                    }

                    let elapsed = seconds(ContinuousClock.now - start)
                    let progress = makeProgress(
                        totalPartitions: states.count,
                        searchedPartitions: searchedPartitions.count,
                        completedPartitions: completedPartitions.count,
                        completedPages: completedPages,
                        resultCount: results.count,
                        elapsedSeconds: elapsed,
                        durationSamples: durationSamples,
                        maximumConcurrency: safeConcurrency,
                        isFinished: false
                    )
                    await onUpdate(PartitionSearchUpdate(results: results, progress: progress))

                    if nextPendingOffset < active.count && results.count < safeResultLimit {
                        let nextPartitionIndex = active[nextPendingOffset]
                        nextPendingOffset += 1
                        let state = states[nextPartitionIndex]
                        let slot = response.slot
                        group.addTask {
                            let pageStart = ContinuousClock.now
                            let page = try await fetchPage(
                                slot,
                                state.root,
                                state.cursor,
                                pageLimit
                            )
                            return Response(
                                slot: slot,
                                partitionIndex: nextPartitionIndex,
                                page: page,
                                durationSeconds: seconds(ContinuousClock.now - pageStart)
                            )
                        }
                    }
                }
            }
            round += 1
        }

        let finalProgress = makeProgress(
            totalPartitions: states.count,
            searchedPartitions: searchedPartitions.count,
            completedPartitions: completedPartitions.count,
            completedPages: completedPages,
            resultCount: results.count,
            elapsedSeconds: seconds(ContinuousClock.now - start),
            durationSamples: durationSamples,
            maximumConcurrency: safeConcurrency,
            isFinished: true
        )
        let outcome = PartitionSearchOutcome(results: results, progress: finalProgress)
        await onUpdate(PartitionSearchUpdate(results: results, progress: finalProgress))
        return outcome
    }

    private static func makeProgress(
        totalPartitions: Int,
        searchedPartitions: Int,
        completedPartitions: Int,
        completedPages: Int,
        resultCount: Int,
        elapsedSeconds: Double,
        durationSamples: [Double],
        maximumConcurrency: Int,
        isFinished: Bool
    ) -> PartitionSearchProgress {
        let eta: Double?
        if isFinished || durationSamples.isEmpty {
            eta = nil
        } else {
            let average = durationSamples.reduce(0, +) / Double(durationSamples.count)
            let remainingPartitions = max(0, totalPartitions - completedPartitions)
            let waves = Int(ceil(Double(remainingPartitions) / Double(max(1, maximumConcurrency))))
            eta = max(0, average * Double(waves))
        }
        return PartitionSearchProgress(
            totalPartitions: totalPartitions,
            searchedPartitions: searchedPartitions,
            completedPartitions: completedPartitions,
            completedPages: completedPages,
            resultCount: resultCount,
            elapsedSeconds: elapsedSeconds,
            estimatedRemainingSeconds: eta,
            isFinished: isFinished
        )
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000_000
    }
}
