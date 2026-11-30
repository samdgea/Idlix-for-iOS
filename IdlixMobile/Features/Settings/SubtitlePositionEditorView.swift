import SwiftUI
#if os(iOS)
import UIKit
#endif

public struct SubtitlePositionEditorView: View {
    @ObservedObject private var appearanceStore = PlayerAppearanceStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var posX: CGFloat = PlayerAppearance.defaultPosX
    @State private var posY: CGFloat = PlayerAppearance.defaultPosY
    @State private var initialX: CGFloat = PlayerAppearance.defaultPosX
    @State private var initialY: CGFloat = PlayerAppearance.defaultPosY
    @State private var dragStartX: CGFloat? = nil
    @State private var dragStartY: CGFloat? = nil
    @State private var showDiscardAlert: Bool = false

    private let nudgeStep: CGFloat = 0.01
    private let restoreOrientationOnDisappear: Bool

    public init(restoreOrientationOnDisappear: Bool = true) {
        self.restoreOrientationOnDisappear = restoreOrientationOnDisappear
    }

    private var isDirty: Bool {
        abs(posX - initialX) > 0.0005 || abs(posY - initialY) > 0.0005
    }

    private var isCentered: Bool {
        SafeBounds.isSnappedToCenter(posX)
    }

    public var body: some View {
        let app = appearanceStore.appearance

        ZStack {
            app.bgColor.ignoresSafeArea()

            VStack(spacing: 10) {
                // Header with live coordinates & center snap indicator
                HStack(spacing: 12) {
                    Button {
                        handleBackAttempt()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text(L10n.back)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                    }
                    .macPlainButtonStyle()

                    Spacer()

                    HStack(spacing: 8) {
                        Text("X: \(Int((posX * 100).rounded()))% • Y: \(Int((posY * 100).rounded()))%")
                            .font(.caption.monospacedDigit().bold())
                            .foregroundColor(isCentered ? .green : .white)

                        if isCentered {
                            Text("CENTER")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.green))
                        }
                    }

                    Spacer()

                    Button {
                        commitAndDismiss()
                    } label: {
                        Text(L10n.save)
                            .font(.subheadline.bold())
                            .foregroundColor(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.yellow))
                    }
                    .macPlainButtonStyle()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                // Interactive Video Preview Area
                GeometryReader { videoGeo in
                    let fontSize = app.subtitleSize.fontSize(for: videoGeo.size)

                    ZStack {
                        // Mock 16:9 / 2.39:1 frame
                        Rectangle()
                            .fill(Color(argb: 0xFF1E222A))

                        // Center vertical guide line
                        Rectangle()
                            .fill(isCentered ? Color.green.opacity(0.45) : Color.white.opacity(0.12))
                            .frame(width: 1)
                            .position(x: videoGeo.size.width * 0.5, y: videoGeo.size.height * 0.5)

                        // Safe bounds frame
                        let minXPt = videoGeo.size.width * SafeBounds.minX
                        let maxXPt = videoGeo.size.width * SafeBounds.maxX
                        let minYPt = videoGeo.size.height * SafeBounds.minYForSize(app.subtitleSize)
                        let maxYPt = videoGeo.size.height * SafeBounds.maxY

                        Path { path in
                            path.addRect(CGRect(x: minXPt, y: minYPt, width: maxXPt - minXPt, height: maxYPt - minYPt))
                        }
                        .stroke(Color.yellow.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))

                        // Sample Draggable Subtitle
                        Text(L10n.previewSampleText)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(app.textColor)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(app.boxColor, in: RoundedRectangle(cornerRadius: 4))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(isCentered ? Color.green : Color.yellow, lineWidth: 1.5)
                            )
                            .position(
                                x: videoGeo.size.width * posX,
                                y: min(max(videoGeo.size.height * posY - fontSize * 0.6, 16), videoGeo.size.height - 16)
                            )
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if dragStartX == nil || dragStartY == nil {
                                    dragStartX = posX
                                    dragStartY = posY
                                }
                                guard let baseX = dragStartX, let baseY = dragStartY,
                                      videoGeo.size.width > 0, videoGeo.size.height > 0 else { return }

                                let deltaX = value.translation.width / videoGeo.size.width
                                let deltaY = value.translation.height / videoGeo.size.height
                                posX = SafeBounds.snapX(baseX + deltaX)
                                posY = SafeBounds.clampY(baseY + deltaY, for: app.subtitleSize)
                            }
                            .onEnded { _ in
                                dragStartX = nil
                                dragStartY = nil
                            }
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
                .padding(.horizontal, 16)

                // Compact Bottom Controls: Nudge 4 directions + Center + Reset
                HStack(spacing: 12) {
                    // 4-Way Nudge Buttons
                    HStack(spacing: 8) {
                        nudgeButton(systemName: "arrow.left") {
                            nudge(dx: -nudgeStep, dy: 0, snapCenter: false)
                        }
                        nudgeButton(systemName: "arrow.up") {
                            nudge(dx: 0, dy: -nudgeStep, snapCenter: false)
                        }
                        nudgeButton(systemName: "arrow.down") {
                            nudge(dx: 0, dy: nudgeStep, snapCenter: false)
                        }
                        nudgeButton(systemName: "arrow.right") {
                            nudge(dx: nudgeStep, dy: 0, snapCenter: false)
                        }
                    }

                    Spacer()

                    Button {
                        posX = SafeBounds.centerX
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "align.horizontal.center")
                            Text(L10n.centerPosition)
                        }
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.15)))
                    }
                    .macPlainButtonStyle()

                    Button {
                        posX = PlayerAppearance.defaultPosX
                        posY = PlayerAppearance.defaultPosY
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                            Text(L10n.resetPosition)
                        }
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.15)))
                    }
                    .macPlainButtonStyle()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarToolbarVisibility(.hidden)
        .interactiveDismissDisabled(isDirty)
        #if os(macOS)
        .focusable()
        .onKeyPress(.leftArrow) {
            nudge(dx: -nudgeStep, dy: 0, snapCenter: false)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            nudge(dx: nudgeStep, dy: 0, snapCenter: false)
            return .handled
        }
        .onKeyPress(.upArrow) {
            nudge(dx: 0, dy: -nudgeStep, snapCenter: false)
            return .handled
        }
        .onKeyPress(.downArrow) {
            nudge(dx: 0, dy: nudgeStep, snapCenter: false)
            return .handled
        }
        .onKeyPress(.escape) {
            handleBackAttempt()
            return .handled
        }
        #endif
        .onAppear {
            let current = appearanceStore.appearance
            posX = SafeBounds.clampX(current.subtitlePosX)
            posY = SafeBounds.clampY(current.subtitlePosY, for: current.subtitleSize)
            initialX = posX
            initialY = posY
            #if os(iOS)
            AppDelegate.setOrientation(.landscape)
            #endif
        }
        .onDisappear {
            #if os(iOS)
            if restoreOrientationOnDisappear {
                AppDelegate.restoreDefaultOrientation(preferPortrait: true)
            }
            #endif
        }
        .alert(L10n.discardChangesTitle, isPresented: $showDiscardAlert) {
            Button(L10n.save) {
                commitAndDismiss()
            }
            Button(L10n.discard, role: .destructive) {
                dismiss()
            }
            Button(L10n.continueEditing, role: .cancel) {}
        } message: {
            Text(L10n.discardChangesMessage)
        }
    }

    private func nudge(dx: CGFloat, dy: CGFloat, snapCenter: Bool) {
        let size = appearanceStore.appearance.subtitleSize
        let nextX = posX + dx
        posX = snapCenter ? SafeBounds.snapX(nextX) : SafeBounds.clampX(nextX)
        posY = SafeBounds.clampY(posY + dy, for: size)
    }

    private func handleBackAttempt() {
        if isDirty {
            showDiscardAlert = true
        } else {
            dismiss()
        }
    }

    private func commitAndDismiss() {
        let finalX = posX
        let finalY = posY
        appearanceStore.update { app in
            app.subtitlePosX = finalX
            app.subtitlePosY = finalY
        }
        initialX = finalX
        initialY = finalY
        dismiss()
    }

    private func nudgeButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white.opacity(0.16)))
        }
        .macPlainButtonStyle()
    }
}
