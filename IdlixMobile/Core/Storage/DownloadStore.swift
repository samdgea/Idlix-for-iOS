import Foundation
import Combine

@MainActor
public final class DownloadStore: ObservableObject {
    public static let shared = DownloadStore()

    private let fileManager = FileManager.default
    private let storeURL: URL

    @Published public private(set) var downloads: [OfflineDownloadItem] = []

    private init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? fileManager.createDirectory(at: appSupport, withIntermediateDirectories: true)
        self.storeURL = appSupport.appendingPathComponent("downloads_v1.json")

        loadDownloads()
    }

    private func loadDownloads() {
        guard fileManager.fileExists(atPath: storeURL.path),
              let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([OfflineDownloadItem].self, from: data) else {
            return
        }
        self.downloads = decoded.sorted { $0.createdAt > $1.createdAt }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(downloads) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    public func upsert(_ item: OfflineDownloadItem) {
        if let idx = downloads.firstIndex(where: { $0.contentId == item.contentId }) {
            downloads[idx] = item
        } else {
            downloads.insert(item, at: 0)
        }
        persist()
    }

    public func getItem(contentId: String) -> OfflineDownloadItem? {
        downloads.first { $0.contentId == contentId }
    }

    public func remove(contentId: String) {
        if let item = getItem(contentId: contentId) {
            try? fileManager.removeItem(at: item.resolvedDownloadDir)
            if let path = item.localPlaylistPath {
                let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
                try? fileManager.removeItem(at: dir)
            }
        }
        downloads.removeAll { $0.contentId == contentId }
        persist()
    }

    public func clearAll() {
        for item in downloads {
            try? fileManager.removeItem(at: item.resolvedDownloadDir)
            if let path = item.localPlaylistPath {
                let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
                try? fileManager.removeItem(at: dir)
            }
        }
        downloads.removeAll()
        persist()
    }
}
