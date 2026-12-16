import Foundation

/// File layout for offline downloads.
///
/// - Raw HLS working files live in `Application Support/Downloads/<contentId>/` so they stay
///   out of the Files app.
/// - Finished, user-facing MP4 files live in `Documents/` (exposed through `UIFileSharingEnabled`):
///   `Movies/<Title> (<Year>)/<Title> (<Year>).mp4` and `Series/<Series>/<S01E02 - Episode>/<S01E02 - Episode>.mp4`.
public enum OfflineStorage {
    public static var documentsRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    public static var internalRoot: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return appSupport.appendingPathComponent("Downloads", isDirectory: true)
    }

    /// Location used by builds before downloads were exposed to the Files app.
    static var legacyInternalRoot: URL {
        documentsRoot.appendingPathComponent("Downloads", isDirectory: true)
    }

    public static var moviesFolder: URL {
        documentsRoot.appendingPathComponent("Movies", isDirectory: true)
    }

    public static var seriesFolder: URL {
        documentsRoot.appendingPathComponent("Series", isDirectory: true)
    }

    public static func internalDirectory(for contentId: String) -> URL {
        internalRoot.appendingPathComponent(contentId, isDirectory: true)
    }

    /// Stored paths embed the app container UUID, which changes across reinstalls and updates.
    /// Paths are therefore persisted relative to `documentsRoot` and resolved at runtime.
    public static func relativeDocumentsPath(for url: URL) -> String? {
        let root = documentsRoot.standardizedFileURL.path
        let target = url.standardizedFileURL.path
        guard target.hasPrefix(root + "/") else { return nil }
        return String(target.dropFirst(root.count + 1))
    }

    public static func documentsURL(forRelativePath relativePath: String) -> URL {
        documentsRoot.appendingPathComponent(relativePath, isDirectory: false)
    }

    /// Moves HLS folders from `Documents/Downloads` into Application Support. Safe to call repeatedly.
    public static func migrateLegacyInternalStorage() {
        let fm = FileManager.default
        let legacy = legacyInternalRoot
        guard fm.fileExists(atPath: legacy.path) else { return }

        try? fm.createDirectory(at: internalRoot, withIntermediateDirectories: true)
        let children = (try? fm.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil)) ?? []
        for child in children {
            let dest = internalRoot.appendingPathComponent(child.lastPathComponent, isDirectory: true)
            if fm.fileExists(atPath: dest.path) {
                try? fm.removeItem(at: child)
            } else {
                try? fm.moveItem(at: child, to: dest)
            }
        }

        let remaining = (try? fm.contentsOfDirectory(atPath: legacy.path)) ?? []
        if remaining.isEmpty {
            try? fm.removeItem(at: legacy)
        }
    }

    // MARK: - Export naming

    public static func exportDestination(for item: OfflineDownloadItem) -> URL {
        let (folder, baseName) = exportFolderAndBaseName(for: item)
        return uniqueURL(in: folder, baseName: baseName, ext: "mp4")
    }

    static func exportFolderAndBaseName(for item: OfflineDownloadItem) -> (URL, String) {
        let isEpisode = item.contentType.lowercased() == "episode"
            || (item.seasonNumber != nil && item.episodeNumber != nil)

        if isEpisode {
            let series = sanitizeFileName(item.seriesTitle ?? "").nonEmpty ?? "Series"
            let episodeName = episodeBaseName(for: item)
            let folder = seriesFolder
                .appendingPathComponent(series, isDirectory: true)
                .appendingPathComponent(episodeName, isDirectory: true)
            return (folder, episodeName)
        }

        var name = sanitizeFileName(item.title).nonEmpty ?? item.contentId
        if let year = item.year?.trimmingCharacters(in: .whitespacesAndNewlines),
           !year.isEmpty,
           !name.contains("(\(year))") {
            name += " (\(year))"
        }
        let folder = moviesFolder.appendingPathComponent(name, isDirectory: true)
        return (folder, name)
    }

    static func episodeBaseName(for item: OfflineDownloadItem) -> String {
        let rawEpisodeTitle = strippedEpisodeLabel(item.episodeTitle ?? "")
        let cleanTitle = sanitizeFileName(rawEpisodeTitle)

        guard let season = item.seasonNumber, let episode = item.episodeNumber else {
            return cleanTitle.nonEmpty ?? sanitizeFileName(item.title).nonEmpty ?? item.contentId
        }

        let code = String(format: "S%02dE%02d", season, episode)
        guard let title = cleanTitle.nonEmpty else { return code }
        return "\(code) - \(title)"
    }

    /// Episode labels are stored as "S1E2: Title"; drop the code so it is not duplicated.
    static func strippedEpisodeLabel(_ label: String) -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^S\d+\s*E\d+\s*[:\-–]\s*"#
        guard let range = trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) else {
            return trimmed
        }
        return String(trimmed[range.upperBound...])
    }

    public static func sanitizeFileName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters).union(.newlines)
        let mapped = raw.unicodeScalars.map { forbidden.contains($0) ? " " : String($0) }.joined()
        let collapsed = mapped
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        // Leading dots would hide the file; cap the length well under the 255-byte limit.
        var result = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if result.utf8.count > 180 {
            while result.utf8.count > 180 { result.removeLast() }
            result = result.trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    static func uniqueURL(in folder: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent("\(baseName).\(ext)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(baseName) (\(counter)).\(ext)")
            counter += 1
        }
        return candidate
    }

    /// Removes empty `Series/<name>` folders left behind after deleting episodes.
    public static func pruneEmptyFolders(startingAt folder: URL) {
        let fm = FileManager.default
        let stopPaths: Set<String> = [
            documentsRoot.standardizedFileURL.path,
            moviesFolder.standardizedFileURL.path,
            seriesFolder.standardizedFileURL.path
        ]
        var current = folder.standardizedFileURL
        while !stopPaths.contains(current.path),
              current.path.hasPrefix(documentsRoot.standardizedFileURL.path),
              let contents = try? fm.contentsOfDirectory(atPath: current.path),
              contents.filter({ $0 != ".DS_Store" }).isEmpty {
            try? fm.removeItem(at: current)
            current = current.deletingLastPathComponent()
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
