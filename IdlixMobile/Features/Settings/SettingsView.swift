import SwiftUI

public struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @ObservedObject private var authStore = AuthSessionStore.shared
    @ObservedObject private var subdlStore = SubdlSettingsStore.shared

    @State private var serverUrl: String = ApiClient.shared.getBaseUrl()
    @State private var deviceId: String = ApiClient.shared.deviceId
    @State private var selectedDns: DoHProvider = ApiClient.shared.getDnsProvider()

    @State private var customSubdlKeyInput: String = SubdlSettingsStore.shared.customApiKey
    @State private var isSubdlKeyRevealed: Bool = false
    @State private var subdlTestResult: String?
    @State private var isTestingSubdl: Bool = false
    @State private var subdlSaveNotice: String?

    @State private var testResult: String?
    @State private var isTestingConnection: Bool = false
    @State private var cacheClearedNotice = false

    public init() {}

    public var body: some View {
        Form {
            // IDLIX Account Card (Top of Settings)
            Section(header: Text(L10n.accountSectionHeader)) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(authStore.isAuthenticated ? Color.green.opacity(0.22) : Color.white.opacity(0.12))
                            .frame(width: 42, height: 42)

                        if let user = authStore.currentUser {
                            Text(user.initials)
                                .font(.subheadline.bold())
                                .foregroundColor(.green)
                        } else {
                            Image(systemName: "person.fill")
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        if let user = authStore.currentUser {
                            Text(L10n.accountSignedInAs(user.effectiveName))
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                            Text(user.planDisplayLabel ?? (user.isSubscriberOrPremium ? "IDLIX+ / Premium" : "Free Member • 1080p"))
                                .font(.caption)
                                .foregroundColor(.green)
                        } else {
                            Text(L10n.accountGuestMode)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                            Text(L10n.accountGuestSubtitle)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Spacer()

                    NavigationLink(destination: AccountView()) {
                        Text(authStore.isAuthenticated ? L10n.accountManage : L10n.accountSignIn)
                            .font(.caption.bold())
                            .foregroundColor(.yellow)
                    }
                    .fixedSize()
                }
                .padding(.vertical, 4)
            }

            // Player & Subtitle Customization
            Section(header: Text(L10n.subtitleAppearanceHeader)) {
                PlayerAppearanceCardView()
            }

            // SubDL 3rd-Party Subtitle (Default / BYOK)
            Section(header: Text(L10n.subdlSectionHeader), footer: Text(L10n.subdlSectionFooter)) {
                Picker(
                    L10n.subdlKeyMode,
                    selection: Binding(
                        get: { subdlStore.mode },
                        set: { newMode in
                            subdlStore.setMode(newMode)
                            subdlTestResult = nil
                            subdlSaveNotice = nil
                        }
                    )
                ) {
                    Text(L10n.subdlModeDefault).tag(SubdlApiKeyMode.default)
                    Text(L10n.subdlModeCustom).tag(SubdlApiKeyMode.custom)
                }

                if subdlStore.mode == .default {
                    HStack {
                        Text(L10n.subdlDefaultKeyActive(SubdlSettingsStore.maskApiKey(SubdlClient.defaultApiKey)))
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        subdlTestButton(candidateKey: SubdlClient.defaultApiKey)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.subdlCustomKeyLabel)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        HStack {
                            if isSubdlKeyRevealed {
                                TextField(L10n.subdlCustomKeyPlaceholder, text: $customSubdlKeyInput)
                                    .autocorrectionDisabled()
                                    .disableAutocapitalization()
                                    .font(.caption.monospaced())
                            } else {
                                SecureField(L10n.subdlCustomKeyPlaceholder, text: $customSubdlKeyInput)
                                    .autocorrectionDisabled()
                                    .disableAutocapitalization()
                                    .font(.caption.monospaced())
                            }

                            Button {
                                isSubdlKeyRevealed.toggle()
                            } label: {
                                Image(systemName: isSubdlKeyRevealed ? "eye.slash" : "eye")
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }

                        HStack(spacing: 14) {
                            Button(L10n.subdlSaveKey) {
                                subdlStore.saveCustomApiKey(customSubdlKeyInput)
                                subdlTestResult = nil
                                subdlSaveNotice = L10n.subdlKeySaved
                            }
                            .font(.caption.bold())
                            .foregroundColor(.yellow)
                            .buttonStyle(.plain)
                            .disabled(customSubdlKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            subdlTestButton(candidateKey: customSubdlKeyInput)

                            Spacer()

                            Button(L10n.subdlResetKey) {
                                subdlStore.clearCustomApiKey()
                                customSubdlKeyInput = ""
                                subdlTestResult = nil
                                subdlSaveNotice = nil
                            }
                            .font(.caption)
                            .foregroundColor(.red)
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let saveNotice = subdlSaveNotice {
                    Text(saveNotice)
                        .font(.caption2)
                        .foregroundColor(.green)
                }

                if let subdlResult = subdlTestResult {
                    Text(subdlResult)
                        .font(.caption2)
                        .foregroundColor(subdlResult.contains("Valid") ? .green : .red)
                }
            }

            // DNS & Network Section
            Section(header: Text(L10n.networkDohHeader), footer: Text(L10n.networkDohFooter)) {
                Picker("DNS Provider", selection: $selectedDns) {
                    ForEach(DoHProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .onChange(of: selectedDns) { _, newValue in
                    ApiClient.shared.setDnsProvider(newValue)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.serverBackendHeader)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack {
                        TextField("https://...", text: $serverUrl)
                            .autocorrectionDisabled()
                            .disableAutocapitalization()

                        Button(action: {
                            ApiClient.shared.setBaseUrl(serverUrl)
                            testConnection()
                        }) {
                            if isTestingConnection {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle())
                            } else {
                                Text(L10n.test)
                                    .font(.caption.bold())
                                    .foregroundColor(.yellow)
                            }
                        }
                    }

                    if let result = testResult {
                        Text(result)
                            .font(.caption2)
                            .foregroundColor(result.contains("HTTP 200") || result.contains("sukses") || result.contains("connected") ? .green : .red)
                    }
                }
            }

            // Sesi Perangkat
            Section(header: Text(L10n.deviceIdentityHeader)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.deviceSessionId)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(deviceId)
                        .font(.caption.monospaced())
                        .foregroundColor(.primary)
                }

                Button("Regenerate Session ID") {
                    let newId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                    ApiClient.shared.setDeviceId(newId)
                    deviceId = newId
                }
                .font(.subheadline)
                .foregroundColor(.yellow)
            }

            // Cache & Pembersihan
            Section(header: Text(L10n.storageCacheHeader)) {
                Button(action: {
                    ImageCacheManager.shared.clearDisk()
                    Task {
                        await DoHResolver.shared.clearCache()
                        await IdlixRepository.shared.clearPlaybackCache()
                    }
                    cacheClearedNotice = true
                    Task {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        await MainActor.run { cacheClearedNotice = false }
                    }
                }) {
                    HStack {
                        Text(L10n.clearCache)
                        Spacer()
                        if cacheClearedNotice {
                            Text(L10n.cacheCleared)
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    }
                }
            }

            // Tentang Aplikasi
            Section(header: Text(L10n.aboutHeader)) {
                HStack {
                    Text(L10n.appVersion)
                    Spacer()
                    Text(appVersionText)
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text(L10n.madeBy)
                    Spacer()
                    Text("Abdilah Sammi")
                        .foregroundColor(.secondary)
                }

                Button {
                    if let url = URL(string: "https://www.threads.com/@everydaysammmy") {
                        openURL(url)
                    }
                } label: {
                    HStack(spacing: 10) {
                        ThreadsLogoBadge()
                        Text("Threads")
                            .foregroundColor(.primary)
                        Spacer()
                        Text("@everydaysammmy")
                            .foregroundColor(.secondary)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                }

                Button {
                    if let url = URL(string: "https://www.instagram.com/everydaysammmy/") {
                        openURL(url)
                    }
                } label: {
                    HStack(spacing: 10) {
                        InstagramLogoBadge()
                        Text("Instagram")
                            .foregroundColor(.primary)
                        Spacer()
                        Text("@everydaysammmy")
                            .foregroundColor(.secondary)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary.opacity(0.75))
                    }
                }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .navigationTitle(L10n.settingsTitle)
        .inlineNavigationBarTitleDisplayMode()
    }

    private var appVersionText: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let shortVersion, !shortVersion.isEmpty {
            if let buildNumber, !buildNumber.isEmpty {
                return "\(shortVersion) (\(buildNumber))"
            }
            return shortVersion
        }
        return "1.0.0"
    }

    @ViewBuilder
    private func subdlTestButton(candidateKey: String) -> some View {
        Button {
            testSubdlKey(candidateKey)
        } label: {
            if isTestingSubdl {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle())
            } else {
                Text(L10n.test)
                    .font(.caption.bold())
                    .foregroundColor(.yellow)
            }
        }
        .buttonStyle(.plain)
        .disabled(isTestingSubdl || candidateKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func testSubdlKey(_ candidateKey: String) {
        isTestingSubdl = true
        subdlTestResult = nil
        subdlSaveNotice = nil

        Task {
            let res = await SubdlClient.shared.testApiKey(candidateKey)
            await MainActor.run {
                isTestingSubdl = false
                switch res {
                case .success(let msg):
                    subdlTestResult = msg
                case .failure(let err):
                    subdlTestResult = L10n.failedStatus(err.localizedDescription)
                }
            }
        }
    }

    private func testConnection() {
        isTestingConnection = true
        testResult = nil

        Task {
            let res = await ApiClient.shared.testBackendConnection(targetUrl: serverUrl)
            await MainActor.run {
                isTestingConnection = false
                switch res {
                case .success(let msg):
                    testResult = msg
                case .failure(let err):
                    testResult = L10n.failedStatus(err.localizedDescription)
                }
            }
        }
    }
}

private struct ThreadsLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                )

            Text("@")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .offset(y: -0.5)
        }
        .frame(width: 24, height: 24)
    }
}

private struct InstagramLogoBadge: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.99, green: 0.75, blue: 0.25),
                            Color(red: 0.95, green: 0.25, blue: 0.35),
                            Color(red: 0.65, green: 0.18, blue: 0.78)
                        ],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    )
                )

            // Minimalist Instagram camera outline
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.white, lineWidth: 1.5)
                    .frame(width: 14, height: 14)

                Circle()
                    .stroke(Color.white, lineWidth: 1.5)
                    .frame(width: 6.5, height: 6.5)

                Circle()
                    .fill(Color.white)
                    .frame(width: 1.8, height: 1.8)
                    .offset(x: 4.2, y: -4.2)
            }
        }
        .frame(width: 24, height: 24)
    }
}
