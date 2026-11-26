import Foundation
import CoreGraphics

public struct PositionedSubtitleCue: Identifiable, Equatable, Sendable {
    public let id: String
    public let text: String
    /// Normalized horizontal anchor (0.15...0.85), middle-aligned.
    public let posX: CGFloat
    /// Normalized vertical bottom anchor (minYForSize...0.95).
    public let posY: CGFloat

    public init(id: String, text: String, posX: CGFloat, posY: CGFloat) {
        self.id = id
        self.text = text
        self.posX = posX
        self.posY = posY
    }
}

public enum CueRepositioner {
    /// Approximate line height fraction used when converting WebVTT `LINE_TYPE_NUMBER` to fraction.
    private static let defaultLineStepFraction: CGFloat = 0.055

    public static func reposition(
        cues: [SubtitleCue],
        appearance: PlayerAppearance
    ) -> [PositionedSubtitleCue] {
        guard !cues.isEmpty else { return [] }

        let size = appearance.subtitleSize
        let clampedX = SafeBounds.clampX(appearance.subtitlePosX)
        let clampedY = SafeBounds.clampY(appearance.subtitlePosY, for: size)

        let deltaX = clampedX - PlayerAppearance.defaultPosX
        let deltaY = clampedY - PlayerAppearance.defaultPosY

        var defaultCues: [SubtitleCue] = []
        var explicitCues: [SubtitleCue] = []

        for cue in cues {
            let trimmed = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if cue.line == nil {
                defaultCues.append(cue)
            } else {
                explicitCues.append(cue)
            }
        }

        var output: [PositionedSubtitleCue] = []

        // 1. Merge standard cues (line == nil) with newline and place at (clampedX, clampedY)
        if !defaultCues.isEmpty {
            let mergedText = defaultCues
                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .joined(separator: "\n")
            output.append(
                PositionedSubtitleCue(
                    id: "default:\(mergedText.hashValue)",
                    text: mergedText,
                    posX: clampedX,
                    posY: clampedY
                )
            )
        }

        // 2. Reposition explicit cues (supporting both fraction & number line types, no double-delta on unset position)
        for (idx, cue) in explicitCues.enumerated() {
            let baseLineFraction: CGFloat
            if let line = cue.line {
                switch cue.lineType ?? .fraction {
                case .fraction:
                    baseLineFraction = line
                case .number:
                    if line < 0 {
                        // Negative line numbers count upward from bottom (e.g. line:-1 ≈ default bottom 0.92)
                        let linesUp = abs(line) - 1
                        baseLineFraction = PlayerAppearance.defaultPosY - (linesUp * defaultLineStepFraction)
                    } else {
                        // Positive line numbers count downward from top
                        baseLineFraction = SafeBounds.minYForSize(size) + (line * defaultLineStepFraction)
                    }
                }
            } else {
                baseLineFraction = PlayerAppearance.defaultPosY
            }

            let targetY = SafeBounds.clampY(baseLineFraction + deltaY, for: size)

            // When cue.position is unset (nil), use clampedX directly (middle anchor) without adding deltaX again.
            let targetX: CGFloat
            if let explicitPos = cue.position {
                targetX = SafeBounds.clampX(explicitPos + deltaX)
            } else {
                targetX = clampedX
            }

            output.append(
                PositionedSubtitleCue(
                    id: "explicit:\(idx):\(cue.id.uuidString)",
                    text: cue.text.trimmingCharacters(in: .whitespacesAndNewlines),
                    posX: targetX,
                    posY: targetY
                )
            )
        }

        return output
    }
}
