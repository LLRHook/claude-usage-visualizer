import Foundation
import AppKit
import Combine

@MainActor
final class UsageHistoryService: ObservableObject {
    // Publish a scalar change without making Combine hold a copy of the month.
    @Published private(set) var revision: UInt = 0
    private(set) var history = UsageHistory()

    private let historyFile: URL?
    private var flushTask: Task<Void, Never>?
    private var isDirty = false

    /// No application paths, timers or observers for synthetic fixtures.
    init(inMemory samples: [UsageDataPoint]) {
        historyFile = nil
        history = UsageHistory(samples)
    }

    init() {
        historyFile = AppPaths.historyFile
        loadHistory()
        startPeriodicFlush()
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.flushToDisk() }
        }
    }

    func record(_ point: UsageDataPoint) {
        history.record(point)
        revision &+= 1
        isDirty = true
    }

    // MARK: - Persistence

    private func loadHistory() {
        guard let historyFile, let data = try? Data(contentsOf: historyFile) else { return }
        do {
            let points = try JSONDecoder.iso8601Decoder.decode([UsageDataPoint].self, from: data)
            history = UsageHistory(points)
        } catch {
            // Backup corrupt file and reset
            let backup = historyFile.deletingPathExtension().appendingPathExtension("backup.json")
            try? FileManager.default.moveItem(at: historyFile, to: backup)
            history = UsageHistory()
        }
    }

    func flushToDisk() {
        guard isDirty, let historyFile else { return }
        do {
            let data = try JSONEncoder.iso8601Encoder.encode(Array(history.points))
            try data.write(to: historyFile, options: .atomic)
            isDirty = false
        } catch {
            // Silently fail — next flush will retry
        }
    }

    private func startPeriodicFlush() {
        flushTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300)) // 5 min
                guard let self else { break }
                self.flushToDisk()
            }
        }
    }
}
