import Foundation

public struct SubtitleTrack: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path + lang }
    public let lang: String
    public let label: String
    public let path: String

    public init(lang: String = "id", label: String = "Indonesian", path: String = "") {
        self.lang = lang
        self.label = label
        self.path = path
    }
}

public enum SubtitleLineType: String, Codable, Equatable, Sendable {
    case fraction
    case number
}

public struct SubtitleCue: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String
    public let line: CGFloat?
    public let lineType: SubtitleLineType?
    public let position: CGFloat?

    public init(
        id: UUID = UUID(),
        startTime: TimeInterval,
        endTime: TimeInterval,
        text: String,
        line: CGFloat? = nil,
        lineType: SubtitleLineType? = nil,
        position: CGFloat? = nil
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.line = line
        self.lineType = lineType
        self.position = position
    }
}
