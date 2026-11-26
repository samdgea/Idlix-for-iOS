import Foundation
import Combine

@MainActor
public final class WatchHistoryStore: ObservableObject {
    public static let shared = WatchHistoryStore()

    private let fileManager = FileManager.default
    private let storeURL: URL

    @Published public private(set) var historyItems: [WatchHistoryItem] = []

    private init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? fileManager.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.storeURL = appSupport.appendingPathComponent("watch_history.json")

        loadHistory()
    }

    private func loadHistory() {
        guard fileManager.fileExists(atPath: storeURL.path),
              let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([WatchHistoryItem].self, from: data) else {
            return
        }
        self.historyItems = decoded.sorted { $0.lastWatchedTime > $1.lastWatchedTime }
    }

    private func persist() {
        let sorted = historyItems.sorted { $0.lastWatchedTime > $1.lastWatchedTime }
        self.historyItems = sorted
        if let data = try? JSONEncoder().encode(sorted) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    public func save(item: WatchHistoryItem) {
        if let index = historyItems.firstIndex(where: { $0.contentId == item.contentId }) {
            historyItems[index] = item
        } else {
            historyItems.insert(item, at: 0)
        }

        // Limit to 50 items
        if historyItems.count > 50 {
            historyItems = Array(historyItems.prefix(50))
        }

        persist()
    }

    public func getItem(contentId: String) -> WatchHistoryItem? {
        historyItems.first { $0.contentId == contentId }
    }

    public func remove(contentId: String) {
        historyItems.removeAll { $0.contentId == contentId }
        persist()
    }

    public func clearAll() {
        historyItems.removeAll()
        persist()
    }

    public var unfinishedItems: [WatchHistoryItem] {
        historyItems.filter { $0.isUnfinished }
    }
}
