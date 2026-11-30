import SwiftUI

public struct PlayerAppearanceCardView: View {
    @ObservedObject private var appearanceStore = PlayerAppearanceStore.shared

    @State private var customBgColor: Color = .black
    @State private var customTextColor: Color = .white
    @State private var customBoxColor: Color = .clear
    @State private var isShowingPositionEditor = false

    public init() {}

    public var body: some View {
        let app = appearanceStore.appearance

        VStack(alignment: .leading, spacing: 16) {
            // 1. Live Mini-Preview 16:9
            liveMiniPreview(app: app)

            // 2. Player Background Color
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.playerBackgroundColor)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ColorMath.backgroundColorPresets) { preset in
                            colorSwatch(
                                argb: preset.argb,
                                isSelected: app.backgroundColor == preset.argb
                            ) {
                                appearanceStore.update { $0.backgroundColor = preset.argb }
                                customBgColor = Color(argb: preset.argb)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }

                ColorPicker(L10n.customColor, selection: $customBgColor, supportsOpacity: false)
                    .font(.subheadline)
                    .onChange(of: customBgColor) { _, newColor in
                        let argb = newColor.toARGB(forceOpaque: true)
                        if argb != appearanceStore.appearance.backgroundColor {
                            appearanceStore.update { $0.backgroundColor = argb }
                            appearanceStore.addRecentCustomColor(argb, forceOpaque: true)
                        }
                    }
            }

            Divider()

            // 3. Subtitle Text Size
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.subtitleTextSize)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                HStack(spacing: 6) {
                    ForEach(SubtitleSize.allCases) { size in
                        let isSelected = app.subtitleSize == size
                        Button {
                            appearanceStore.update { $0.subtitleSize = size }
                        } label: {
                            Text(size.shortLabel)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundColor(isSelected ? .black : .white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule().fill(isSelected ? Color.yellow : Color.white.opacity(0.14))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            // 4. Subtitle Text Color
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.subtitleTextColor)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ColorMath.subtitleTextColorPresets) { preset in
                            colorSwatch(
                                argb: preset.argb,
                                isSelected: app.subtitleTextColor == preset.argb
                            ) {
                                appearanceStore.update { $0.subtitleTextColor = preset.argb }
                                customTextColor = Color(argb: preset.argb)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }

                ColorPicker(L10n.customColor, selection: $customTextColor, supportsOpacity: false)
                    .font(.subheadline)
                    .onChange(of: customTextColor) { _, newColor in
                        let argb = newColor.toARGB(forceOpaque: true)
                        if argb != appearanceStore.appearance.subtitleTextColor {
                            appearanceStore.update { $0.subtitleTextColor = argb }
                            appearanceStore.addRecentCustomColor(argb, forceOpaque: true)
                        }
                    }
            }

            Divider()

            // 5. Subtitle Box Background
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.subtitleBoxBackground)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)

                HStack(spacing: 6) {
                    ForEach(ColorMath.subtitleBoxColorPresets) { preset in
                        let isSelected = app.subtitleBoxColor == preset.argb
                        Button {
                            appearanceStore.update { $0.subtitleBoxColor = preset.argb }
                            customBoxColor = Color(argb: preset.argb)
                        } label: {
                            Text(preset.name)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundColor(isSelected ? .black : .white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule().fill(isSelected ? Color.yellow : Color.white.opacity(0.14))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                ColorPicker(L10n.customColorWithOpacity, selection: $customBoxColor, supportsOpacity: true)
                    .font(.subheadline)
                    .onChange(of: customBoxColor) { _, newColor in
                        let argb = newColor.toARGB(forceOpaque: false)
                        if argb != appearanceStore.appearance.subtitleBoxColor {
                            appearanceStore.update { $0.subtitleBoxColor = argb }
                            appearanceStore.addRecentCustomColor(argb, forceOpaque: false)
                        }
                    }
            }

            // Recent Custom Colors (up to 6)
            if !appearanceStore.recentCustomColors.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.recentCustomColors)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(appearanceStore.recentCustomColors, id: \.self) { argb in
                                colorSwatch(argb: argb, isSelected: app.subtitleTextColor == argb) {
                                    let opaque = ColorMath.forceOpaque(argb)
                                    appearanceStore.update { $0.subtitleTextColor = opaque }
                                    customTextColor = Color(argb: opaque)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            Divider()

            // 6. Subtitle Position
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.subtitlePosition)
                        .font(.subheadline.weight(.medium))
                    Text("X: \(Int((app.subtitlePosX * 100).rounded()))% • Y: \(Int((app.subtitlePosY * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    isShowingPositionEditor = true
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.adjustSubtitlePosition)
                        Image(systemName: "arrow.right")
                    }
                    .font(.caption.bold())
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.yellow))
                }
                .buttonStyle(.plain)
            }

            Divider()

            // 7. Reset All Appearance
            Button(role: .destructive) {
                appearanceStore.resetAll()
                syncColorPickers()
            } label: {
                Text(L10n.resetAppearanceDefault)
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .buttonStyle(.plain)
            .foregroundColor(.red)
        }
        .padding(.vertical, 6)
        .onAppear {
            syncColorPickers()
        }
        .editorFullScreenPresentation(isPresented: $isShowingPositionEditor) {
            NavigationStack {
                SubtitlePositionEditorView()
            }
        }
    }

    private func syncColorPickers() {
        customBgColor = appearanceStore.appearance.bgColor
        customTextColor = appearanceStore.appearance.textColor
        customBoxColor = appearanceStore.appearance.boxColor
    }

    private func liveMiniPreview(app: PlayerAppearance) -> some View {
        ZStack {
            // Outer 16:9 player background (letterbox area)
            RoundedRectangle(cornerRadius: 10)
                .fill(app.bgColor)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )

            // Inner 2.39:1 cinemascope dark video frame (#1E222A)
            GeometryReader { geo in
                let frameHeight = geo.size.width / 2.39
                ZStack {
                    Rectangle()
                        .fill(Color(argb: 0xFF1E222A))
                        .frame(width: geo.size.width, height: min(frameHeight, geo.size.height))
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)

                    Text(L10n.previewSampleText)
                        .font(.system(size: app.subtitleSize.miniPreviewPointSize, weight: .semibold))
                        .foregroundStyle(app.textColor)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(app.boxColor, in: RoundedRectangle(cornerRadius: 4))
                        .position(
                            x: geo.size.width * app.subtitlePosX,
                            y: min(max(geo.size.height * app.subtitlePosY - 8, 12), geo.size.height - 12)
                        )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
    }

    private func colorSwatch(argb: UInt32, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color(argb: argb))
                    .frame(width: 28, height: 28)
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.35), lineWidth: 1)
                    )

                if isSelected {
                    Circle()
                        .stroke(Color.yellow, lineWidth: 2.5)
                        .frame(width: 34, height: 34)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
