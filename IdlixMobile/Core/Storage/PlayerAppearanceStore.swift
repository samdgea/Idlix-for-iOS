import SwiftUI
import Combine

public enum SubtitleSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small = "SMALL"
    case medium = "MEDIUM"
    case large = "LARGE"
    case extraLarge = "EXTRA_LARGE"

    public var id: String { rawValue }

    /// Proportional fraction of the video/overlay container reference height.
    public var fraction: CGFloat {
        switch self {
        case .small: return 0.040
        case .medium: return 0.0533
        case .large: return 0.065
        case .extraLarge: return 0.080
        }
    }

    /// Computes an orientation-consistent subtitle font size for the given container.
    /// Uses the shorter container dimension so portrait screens do not scale
    /// subtitles by the full vertical screen height (>2x landscape height).
    public func fontSize(for containerSize: CGSize) -> CGFloat {
        let referenceHeight = min(containerSize.width, containerSize.height)
        return max(12, referenceHeight * fraction)
    }

    /// Single source of truth for minimum safe Y position per subtitle size.
    public var minY: CGFloat {
        switch self {
        case .small: return 0.08
        case .medium: return 0.10
        case .large: return 0.12
        case .extraLarge: return 0.15
        }
    }

    /// Fallback point size used in compact 16:9 mini-preview cards.
    public var miniPreviewPointSize: CGFloat {
        switch self {
        case .small: return 11
        case .medium: return 13
        case .large: return 16
        case .extraLarge: return 19
        }
    }

    public var shortLabel: String {
        switch self {
        case .small: return "Kecil"
        case .medium: return "Sedang"
        case .large: return "Besar"
        case .extraLarge: return "Sangat Besar"
        }
    }
}

public enum SafeBounds {
    public static let minX: CGFloat = 0.15
    public static let maxX: CGFloat = 0.85
    public static let maxY: CGFloat = 0.95
    public static let centerX: CGFloat = 0.50
    public static let snapThresholdX: CGFloat = 0.018

    public static func minYForSize(_ size: SubtitleSize) -> CGFloat {
        size.minY
    }

    public static func clampX(_ x: CGFloat) -> CGFloat {
        min(max(x, minX), maxX)
    }

    public static func clampY(_ y: CGFloat, for size: SubtitleSize) -> CGFloat {
        min(max(y, minYForSize(size)), maxY)
    }

    public static func snapX(_ x: CGFloat) -> CGFloat {
        let clamped = clampX(x)
        if abs(clamped - centerX) <= snapThresholdX {
            return centerX
        }
        return clamped
    }

    public static func isSnappedToCenter(_ x: CGFloat) -> Bool {
        abs(x - centerX) <= 0.001
    }
}

public struct PlayerAppearance: Codable, Equatable, Sendable {
    public static let defaultBgColor: UInt32 = 0xFF000000
    public static let defaultSubTextColor: UInt32 = 0xFFFFFFFF
    public static let defaultSubBoxColor: UInt32 = 0x00000000
    public static let defaultPosX: CGFloat = 0.50
    public static let defaultPosY: CGFloat = 0.92

    public static let minX: CGFloat = SafeBounds.minX
    public static let maxX: CGFloat = SafeBounds.maxX
    public static let maxY: CGFloat = SafeBounds.maxY

    public var backgroundColor: UInt32
    public var subtitleTextColor: UInt32
    public var subtitleBoxColor: UInt32
    public var subtitleSize: SubtitleSize
    public var subtitlePosX: CGFloat
    public var subtitlePosY: CGFloat

    public init(
        backgroundColor: UInt32 = defaultBgColor,
        subtitleTextColor: UInt32 = defaultSubTextColor,
        subtitleBoxColor: UInt32 = defaultSubBoxColor,
        subtitleSize: SubtitleSize = .medium,
        subtitlePosX: CGFloat = defaultPosX,
        subtitlePosY: CGFloat = defaultPosY
    ) {
        self.backgroundColor = ColorMath.forceOpaque(backgroundColor)
        self.subtitleTextColor = ColorMath.forceOpaque(subtitleTextColor)
        self.subtitleBoxColor = subtitleBoxColor
        self.subtitleSize = subtitleSize
        self.subtitlePosX = SafeBounds.clampX(subtitlePosX)
        self.subtitlePosY = SafeBounds.clampY(subtitlePosY, for: subtitleSize)
    }

    public var bgColor: Color { Color(argb: backgroundColor) }
    public var textColor: Color { Color(argb: subtitleTextColor) }
    public var boxColor: Color { Color(argb: subtitleBoxColor) }

    public mutating func normalizeAndClamp() {
        backgroundColor = ColorMath.forceOpaque(backgroundColor)
        subtitleTextColor = ColorMath.forceOpaque(subtitleTextColor)
        subtitlePosX = SafeBounds.clampX(subtitlePosX)
        subtitlePosY = SafeBounds.clampY(subtitlePosY, for: subtitleSize)
    }
}

@MainActor
public final class PlayerAppearanceStore: ObservableObject {
    public static let shared = PlayerAppearanceStore()
    public static let maxRecentCustomColors = 6

    private enum Keys {
        static let bgColor = "idlix_player_bg_color"
        static let subTextColor = "idlix_player_sub_text_color"
        static let subBoxColor = "idlix_player_sub_box_color"
        static let subSize = "idlix_player_sub_size"
        static let subPosX = "idlix_player_sub_pos_x"
        static let subPosY = "idlix_player_sub_pos_y"
        static let recentCustomColors = "idlix_player_recent_custom_colors"
    }

    private let userDefaults: UserDefaults

    @Published public private(set) var appearance: PlayerAppearance
    @Published public private(set) var recentCustomColors: [UInt32]

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.appearance = Self.loadAppearance(from: userDefaults)
        self.recentCustomColors = Self.loadRecentColors(from: userDefaults)
    }

    private static func loadAppearance(from defaults: UserDefaults) -> PlayerAppearance {
        let size: SubtitleSize = {
            if let raw = defaults.string(forKey: Keys.subSize),
               let parsed = SubtitleSize(rawValue: raw) {
                return parsed
            }
            return .medium
        }()

        let bgColor: UInt32 = defaults.object(forKey: Keys.bgColor) != nil
            ? UInt32(truncatingIfNeeded: defaults.integer(forKey: Keys.bgColor))
            : PlayerAppearance.defaultBgColor

        let textColor: UInt32 = defaults.object(forKey: Keys.subTextColor) != nil
            ? UInt32(truncatingIfNeeded: defaults.integer(forKey: Keys.subTextColor))
            : PlayerAppearance.defaultSubTextColor

        let boxColor: UInt32 = defaults.object(forKey: Keys.subBoxColor) != nil
            ? UInt32(truncatingIfNeeded: defaults.integer(forKey: Keys.subBoxColor))
            : PlayerAppearance.defaultSubBoxColor

        let posX: CGFloat = defaults.object(forKey: Keys.subPosX) != nil
            ? CGFloat(defaults.double(forKey: Keys.subPosX))
            : PlayerAppearance.defaultPosX

        let posY: CGFloat = defaults.object(forKey: Keys.subPosY) != nil
            ? CGFloat(defaults.double(forKey: Keys.subPosY))
            : PlayerAppearance.defaultPosY

        return PlayerAppearance(
            backgroundColor: bgColor,
            subtitleTextColor: textColor,
            subtitleBoxColor: boxColor,
            subtitleSize: size,
            subtitlePosX: posX,
            subtitlePosY: posY
        )
    }

    private static func loadRecentColors(from defaults: UserDefaults) -> [UInt32] {
        guard let rawNumbers = defaults.array(forKey: Keys.recentCustomColors) as? [NSNumber] else {
            return []
        }
        var seen = Set<UInt32>()
        var result: [UInt32] = []
        for num in rawNumbers {
            let val = num.uint32Value
            if seen.insert(val).inserted {
                result.append(val)
            }
            if result.count >= maxRecentCustomColors {
                break
            }
        }
        return result
    }

    private func persistAppearance(_ value: PlayerAppearance) {
        userDefaults.set(Int(bitPattern: UInt(value.backgroundColor)), forKey: Keys.bgColor)
        userDefaults.set(Int(bitPattern: UInt(value.subtitleTextColor)), forKey: Keys.subTextColor)
        userDefaults.set(Int(bitPattern: UInt(value.subtitleBoxColor)), forKey: Keys.subBoxColor)
        userDefaults.set(value.subtitleSize.rawValue, forKey: Keys.subSize)
        userDefaults.set(Double(value.subtitlePosX), forKey: Keys.subPosX)
        userDefaults.set(Double(value.subtitlePosY), forKey: Keys.subPosY)
        userDefaults.synchronize()
    }

    private func persistRecentColors(_ colors: [UInt32]) {
        let boxed = colors.map { NSNumber(value: $0) }
        userDefaults.set(boxed, forKey: Keys.recentCustomColors)
        userDefaults.synchronize()
    }

    public func update(_ block: (inout PlayerAppearance) -> Void) {
        var next = appearance
        block(&next)
        next.normalizeAndClamp()
        appearance = next
        persistAppearance(next)
    }

    public func addRecentCustomColor(_ argb: UInt32, forceOpaque: Bool = false) {
        let normalized = forceOpaque ? ColorMath.forceOpaque(argb) : argb
        var updated = recentCustomColors.filter { $0 != normalized }
        updated.insert(normalized, at: 0)
        if updated.count > Self.maxRecentCustomColors {
            updated = Array(updated.prefix(Self.maxRecentCustomColors))
        }
        recentCustomColors = updated
        persistRecentColors(updated)
    }

    public func resetPosition() {
        update { app in
            app.subtitlePosX = PlayerAppearance.defaultPosX
            app.subtitlePosY = PlayerAppearance.defaultPosY
        }
    }

    public func resetAll() {
        let defaults = PlayerAppearance()
        appearance = defaults
        persistAppearance(defaults)
    }

    public func resetToDefaults() {
        resetAll()
    }
}
