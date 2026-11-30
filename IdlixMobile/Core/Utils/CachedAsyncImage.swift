import SwiftUI
import Combine
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public final class ImageCacheManager: @unchecked Sendable {
    public static let shared = ImageCacheManager()

    private let memoryCache = NSCache<NSString, PlatformImage>()
    private let fileManager = FileManager.default
    private let diskCacheURL: URL

    private init() {
        memoryCache.countLimit = 150
        memoryCache.totalCostLimit = 100 * 1024 * 1024 // 100 MB

        let paths = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)
        diskCacheURL = paths[0].appendingPathComponent("ImageCache", isDirectory: true)

        try? fileManager.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }

    private func diskKey(for key: String) -> String {
        let hash = key.utf8.reduce(5381) { ($0 << 5) &+ $0 &+ Int($1) }
        return String(format: "%016lx", hash)
    }

    public func get(forKey key: String) -> PlatformImage? {
        if let memoryImage = memoryCache.object(forKey: key as NSString) {
            return memoryImage
        }

        let fileURL = diskCacheURL.appendingPathComponent(diskKey(for: key))
        guard let data = try? Data(contentsOf: fileURL),
              let diskImage = PlatformImage(data: data) else {
            return nil
        }

        memoryCache.setObject(diskImage, forKey: key as NSString)
        return diskImage
    }

    public func set(_ image: PlatformImage, forKey key: String, rawData: Data? = nil) {
        memoryCache.setObject(image, forKey: key as NSString)

        Task(priority: .background) { [weak self] in
            guard let self = self else { return }
            let fileURL = self.diskCacheURL.appendingPathComponent(self.diskKey(for: key))
            if let data = rawData ?? image.jpegEncodedData(compressionQuality: 0.85) {
                try? data.write(to: fileURL)
            }
        }
    }

    public func clearDisk() {
        memoryCache.removeAllObjects()
        try? fileManager.removeItem(at: diskCacheURL)
        try? fileManager.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }
}

@MainActor
public final class ImageLoader: ObservableObject {
    @Published public var image: PlatformImage?
    @Published public var isLoading: Bool = false

    public func load(from urlString: String?) {
        guard let urlString = urlString, !urlString.isEmpty else { return }

        if let cached = ImageCacheManager.shared.get(forKey: urlString) {
            self.image = cached
            return
        }

        guard let url = URL(string: urlString) else { return }

        self.isLoading = true
        Task {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let downloaded = PlatformImage(data: data) else {
                    await MainActor.run { self.isLoading = false }
                    return
                }

                ImageCacheManager.shared.set(downloaded, forKey: urlString, rawData: data)
                await MainActor.run {
                    self.image = downloaded
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                }
            }
        }
    }
}

public struct CachedAsyncImage<Content: View, Placeholder: View>: View {
    private let urlString: String?
    private let content: (Image) -> Content
    private let placeholder: () -> Placeholder

    @StateObject private var loader = ImageLoader()

    public init(
        url: String?,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.urlString = url
        self.content = content
        self.placeholder = placeholder
    }

    public var body: some View {
        Group {
            if let image = loader.image {
                content(Image(platformImage: image))
            } else {
                placeholder()
            }
        }
        .onAppear {
            loader.load(from: urlString)
        }
        .onChange(of: urlString) { _, newUrl in
            loader.load(from: newUrl)
        }
    }
}
