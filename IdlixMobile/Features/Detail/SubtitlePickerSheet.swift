import SwiftUI

public struct SubtitlePickerSheet: View {
    @ObservedObject private var appearanceStore = PlayerAppearanceStore.shared
    @Environment(\.dismiss) private var dismiss

    public let availableSubtitles: [SubtitleTrack]
    public let selectedSubtitle: SubtitleTrack?
    public let contentTitle: String
    public let contentType: String
    public let onSelect: (SubtitleTrack?) -> Void
    public let onOpenPositionEditor: (() -> Void)?

    @State private var selectedTab: Int = 0
    @State private var customTextColor: Color = .white
    @State private var customBoxColor: Color = .clear

    @State private var subdlQuery: String = ""
    @State private var subdlLangFilter: SubdlLanguageFilter = .both
    @State private var subdlResults: [SubtitleTrack] = []
    @State private var isSearchingSubdl: Bool = false
    @State private var hasSearchedSubdl: Bool = false
    @State private var subdlErrorMessage: String?

    public init(
        availableSubtitles: [SubtitleTrack],
        selectedSubtitle: SubtitleTrack?,
        contentTitle: String = "",
        contentType: String = "movie",
        onSelect: @escaping (SubtitleTrack?) -> Void,
        onOpenPositionEditor: (() -> Void)? = nil
    ) {
        self.availableSubtitles = availableSubtitles
        self.selectedSubtitle = selectedSubtitle
        self.contentTitle = contentTitle
        self.contentType = contentType
        self.onSelect = onSelect
        self.onOpenPositionEditor = onOpenPositionEditor
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    Text(L10n.subtitleTabTracks).tag(0)
                    Text(L10n.subtitleTabAppearance).tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 10)

                if selectedTab == 0 {
                    tracksList
                } else {
                    appearanceList
                }
            }
            .navigationTitle(L10n.audioAndSubtitles)
            .inlineNavigationBarTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.done) {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            customTextColor = appearanceStore.appearance.textColor
            customBoxColor = appearanceStore.appearance.boxColor
            if subdlQuery.isEmpty && !contentTitle.isEmpty {
                let cleaned = SubdlClient.cleanFilmTitle(contentTitle)
                subdlQuery = cleaned.isEmpty ? contentTitle : cleaned
            }
        }
        .adaptiveMediumLargeSheet(macWidth: 520, macHeight: 580)
    }

    private var tracksList: some View {
        List {
            Section(header: Text(L10n.subtitleTracks)) {
                Button(action: {
                    onSelect(nil)
                    dismiss()
                }) {
                    HStack {
                        Text(L10n.subtitlesOff)
                            .foregroundColor(.primary)
                        Spacer()
                        if selectedSubtitle == nil {
                            Image(systemName: "checkmark")
                                .foregroundColor(.yellow)
                        }
                    }
                }

                ForEach(availableSubtitles) { sub in
                    subtitleRow(sub)
                }
            }

            Section(header: Text(L10n.subdlSubtitles)) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField(L10n.subdlSearchPlaceholder, text: $subdlQuery)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit {
                                performSubdlSearch()
                            }

                        Button(action: performSubdlSearch) {
                            Text(L10n.subdlSearchButton)
                                .font(.caption.bold())
                                .foregroundColor(.black)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color.yellow))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSearchingSubdl || subdlQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Picker("", selection: $subdlLangFilter) {
                        ForEach(SubdlLanguageFilter.allCases) { filter in
                            Text(filter.label).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 4)

                if isSearchingSubdl {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L10n.searchingSubdl)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                } else if let error = subdlErrorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                } else if hasSearchedSubdl && subdlResults.isEmpty {
                    Text(L10n.noSubdlFound)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(subdlResults) { sub in
                        subtitleRow(sub)
                    }
                }
            }
        }
    }

    private func subtitleRow(_ sub: SubtitleTrack) -> some View {
        Button(action: {
            onSelect(sub)
            dismiss()
        }) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sub.label)
                        .font(.body)
                        .foregroundColor(.primary)
                        .lineLimit(2)
                    Text(sub.lang.uppercased())
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if selectedSubtitle?.id == sub.id {
                    Image(systemName: "checkmark")
                        .foregroundColor(.yellow)
                }
            }
        }
    }

    private func performSubdlSearch() {
        let trimmed = subdlQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearchingSubdl = true
        hasSearchedSubdl = true
        subdlErrorMessage = nil

        let apiType: String? = (contentType == "series" || contentType == "tv_series" || contentType == "episode") ? "tv" : "movie"
        let langs = subdlLangFilter.codes

        Task {
            let result = await SubdlClient.shared.searchSubtitles(
                query: trimmed,
                type: apiType,
                languages: langs,
                cleanTitle: false,
                limit: 15
            )
            await MainActor.run {
                isSearchingSubdl = false
                subdlResults = result.tracks
                subdlErrorMessage = result.errorMessage
            }
        }
    }

    private var appearanceList: some View {
        let app = appearanceStore.appearance

        return List {
            // Ukuran Teks
            Section(header: Text(L10n.subtitleTextSize)) {
                HStack(spacing: 8) {
                    ForEach(SubtitleSize.allCases) { size in
                        let isSelected = app.subtitleSize == size
                        Button {
                            appearanceStore.update { $0.subtitleSize = size }
                        } label: {
                            Text(size.shortLabel)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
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
                .padding(.vertical, 4)
            }

            // Warna Teks
            Section(header: Text(L10n.subtitleTextColor)) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(ColorMath.subtitleTextColorPresets) { preset in
                            swatchButton(
                                argb: preset.argb,
                                isSelected: app.subtitleTextColor == preset.argb
                            ) {
                                appearanceStore.update { $0.subtitleTextColor = preset.argb }
                                customTextColor = Color(argb: preset.argb)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                ColorPicker(L10n.customColor, selection: $customTextColor, supportsOpacity: false)
                    .onChange(of: customTextColor) { _, newColor in
                        let argb = newColor.toARGB(forceOpaque: true)
                        if argb != appearanceStore.appearance.subtitleTextColor {
                            appearanceStore.update { $0.subtitleTextColor = argb }
                            appearanceStore.addRecentCustomColor(argb, forceOpaque: true)
                        }
                    }
            }

            // Warna Latar Kotak Subtitle
            Section(header: Text(L10n.subtitleBoxBackground)) {
                HStack(spacing: 8) {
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
                .padding(.vertical, 4)

                ColorPicker(L10n.customColorWithOpacity, selection: $customBoxColor, supportsOpacity: true)
                    .onChange(of: customBoxColor) { _, newColor in
                        let argb = newColor.toARGB(forceOpaque: false)
                        if argb != appearanceStore.appearance.subtitleBoxColor {
                            appearanceStore.update { $0.subtitleBoxColor = argb }
                            appearanceStore.addRecentCustomColor(argb, forceOpaque: false)
                        }
                    }
            }

            // Posisi & Reset
            Section {
                if let onOpenPositionEditor {
                    Button {
                        onOpenPositionEditor()
                    } label: {
                        HStack {
                            Label(L10n.adjustSubtitlePositionInVideo, systemImage: "hand.draw")
                                .foregroundColor(.yellow)
                            Spacer()
                            Text("X: \(Int((app.subtitlePosX * 100).rounded()))% • Y: \(Int((app.subtitlePosY * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Button(role: .destructive) {
                    appearanceStore.resetAll()
                    customTextColor = appearanceStore.appearance.textColor
                    customBoxColor = appearanceStore.appearance.boxColor
                } label: {
                    Text(L10n.resetAppearanceDefault)
                }
            }
        }
    }

    private func swatchButton(argb: UInt32, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color(argb: argb))
                    .frame(width: 30, height: 30)
                    .overlay(
                        Circle().stroke(Color.white.opacity(0.3), lineWidth: 1)
                    )

                if isSelected {
                    Circle()
                        .stroke(Color.yellow, lineWidth: 2.5)
                        .frame(width: 36, height: 36)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

private enum SubdlLanguageFilter: String, CaseIterable, Identifiable {
    case id
    case en
    case both

    var id: String { rawValue }

    var label: String {
        switch self {
        case .id: return "ID"
        case .en: return "EN"
        case .both: return "ID + EN"
        }
    }

    var codes: [String] {
        switch self {
        case .id: return ["id"]
        case .en: return ["en"]
        case .both: return ["id", "en"]
        }
    }
}
