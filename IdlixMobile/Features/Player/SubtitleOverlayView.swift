import SwiftUI

public struct SubtitleOverlayView: View {
    @ObservedObject private var appearanceStore = PlayerAppearanceStore.shared
    public let currentTime: TimeInterval
    public let cues: [SubtitleCue]

    public init(currentTime: TimeInterval, cues: [SubtitleCue]) {
        self.currentTime = currentTime
        self.cues = cues
    }

    private var activeCues: [SubtitleCue] {
        cues.filter { currentTime >= $0.startTime && currentTime <= $0.endTime }
    }

    public var body: some View {
        GeometryReader { geo in
            let app = appearanceStore.appearance
            let positioned = CueRepositioner.reposition(cues: activeCues, appearance: app)
            let fontSize = max(12, geo.size.height * app.subtitleSize.fraction)

            ZStack {
                ForEach(positioned) { item in
                    PositionedSubtitleText(
                        text: item.text,
                        fontSize: fontSize,
                        textColor: app.textColor,
                        boxColor: app.boxColor,
                        maxWidth: geo.size.width * 0.86,
                        containerSize: geo.size,
                        posX: item.posX,
                        posY: item.posY
                    )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
    }
}

private struct PositionedSubtitleText: View {
    let text: String
    let fontSize: CGFloat
    let textColor: Color
    let boxColor: Color
    let maxWidth: CGFloat
    let containerSize: CGSize
    let posX: CGFloat
    let posY: CGFloat

    @State private var measuredSize: CGSize = .zero

    var body: some View {
        let halfW = measuredSize.width / 2
        let rawCenterX = containerSize.width * posX
        let clampedCenterX = min(max(rawCenterX, halfW + 8), max(halfW + 8, containerSize.width - halfW - 8))

        // Bottom-center alignment: posY represents the bottom edge of the subtitle block
        let rawBottomY = containerSize.height * posY
        let centerY = max(measuredSize.height / 2 + 8, min(rawBottomY - measuredSize.height / 2, containerSize.height - measuredSize.height / 2 - 4))

        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(textColor)
            .multilineTextAlignment(.center)
            .shadow(color: .black, radius: 1.5, x: 0, y: 1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(boxColor, in: RoundedRectangle(cornerRadius: 4))
            .frame(maxWidth: maxWidth)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                GeometryReader { textGeo in
                    Color.clear
                        .onAppear {
                            measuredSize = textGeo.size
                        }
                        .onChange(of: textGeo.size) { _, newSize in
                            measuredSize = newSize
                        }
                }
            )
            .position(x: clampedCenterX, y: centerY)
    }
}
