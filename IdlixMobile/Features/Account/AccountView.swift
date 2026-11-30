import SwiftUI

public struct AccountView: View {
    @ObservedObject private var sessionStore = AuthSessionStore.shared
    @StateObject private var viewModel = AccountViewModel()
    @Environment(\.dismiss) private var dismiss

    public let presentedInSheet: Bool

    public init(presentedInSheet: Bool = false) {
        self.presentedInSheet = presentedInSheet
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch sessionStore.authState {
                case .guest:
                    guestLoginContent
                case .authenticated(let user):
                    authenticatedContent(user: user)
                }
            }
            #if os(macOS)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
            #endif
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.05).ignoresSafeArea())
        .navigationTitle(L10n.accountTitle)
        .inlineNavigationBarTitleDisplayMode()
        .toolbar {
            if presentedInSheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.close) {
                        dismiss()
                    }
                }
            }
        }
        .task {
            await viewModel.onAppear()
        }
        .alert(item: $viewModel.deviceLimitPrompt) { prompt in
            Alert(
                title: Text(L10n.accountDeviceLimitTitle),
                message: Text(
                    prompt.limit > 0
                        ? L10n.accountDeviceLimitMessage(prompt.currentCount, prompt.limit)
                        : prompt.message
                ),
                primaryButton: .destructive(Text(L10n.accountReplaceSession)) {
                    Task {
                        await viewModel.confirmReplaceExistingSessions()
                    }
                },
                secondaryButton: .cancel(Text(L10n.cancel))
            )
        }
    }

    // MARK: - Guest Sign-In View
    private var guestLoginContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .font(.system(size: 32))
                        .foregroundColor(.yellow)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.accountSignInHeader)
                            .font(.title3.bold())
                            .foregroundColor(.white)
                        Text(L10n.accountGuestSubtitle)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.7))
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    benefitRow(icon: "sparkles.tv", text: L10n.accountBenefit1080p)
                    benefitRow(icon: "checkmark.shield", text: L10n.accountBenefitLimits)
                }
                .padding(.top, 6)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.11)))

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.accountIdentifierLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.8))

                    TextField(L10n.accountIdentifierPlaceholder, text: $viewModel.identifier)
                        .textFieldStyle(.plain)
                        .emailKeyboardType()
                        .textContentType(.username)
                        .autocorrectionDisabled()
                        .disableAutocapitalization()
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.14)))
                        .foregroundColor(.white)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.accountPasswordLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.8))

                    HStack {
                        Group {
                            if viewModel.isPasswordVisible {
                                TextField(L10n.accountPasswordPlaceholder, text: $viewModel.password)
                                    .textFieldStyle(.plain)
                                    .textContentType(.password)
                                    .autocorrectionDisabled()
                                    .disableAutocapitalization()
                            } else {
                                SecureField(L10n.accountPasswordPlaceholder, text: $viewModel.password)
                                    .textFieldStyle(.plain)
                                    .textContentType(.password)
                            }
                        }
                        .foregroundColor(.white)

                        Button {
                            viewModel.isPasswordVisible.toggle()
                        } label: {
                            Image(systemName: viewModel.isPasswordVisible ? "eye.slash" : "eye")
                                .foregroundColor(.white.opacity(0.6))
                        }
                        .macPlainButtonStyle()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.14)))
                }

                if let error = viewModel.errorMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.14)))
                }

                Button {
                    Task {
                        await viewModel.signIn()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if viewModel.isLoading {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .black))
                        } else {
                            Image(systemName: "arrow.right.circle.fill")
                        }
                        Text(L10n.accountSignIn)
                            .font(.headline)
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.yellow))
                }
                .macPlainButtonStyle()
                .disabled(viewModel.isLoading)
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.11)))
        }
    }

    private func benefitRow(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(.green)
            Text(text)
                .font(.caption)
                .foregroundColor(.white.opacity(0.85))
        }
    }

    // MARK: - Authenticated Profile & Sessions View
    private func authenticatedContent(user: IdlixUser) -> some View {
        VStack(spacing: 16) {
            // Profile Card
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(user.isSubscriberOrPremium ? Color.yellow.opacity(0.25) : Color.green.opacity(0.25))
                            .frame(width: 56, height: 56)
                        Text(user.initials)
                            .font(.title3.bold())
                            .foregroundColor(user.isSubscriberOrPremium ? .yellow : .green)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(user.effectiveName)
                            .font(.headline)
                            .foregroundColor(.white)

                        if let email = user.email, !email.isEmpty {
                            Text(email)
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.7))
                        }

                        Text(planBadgeText(for: user))
                            .font(.caption2.bold())
                            .foregroundColor(user.isSubscriberOrPremium ? .black : .green)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(
                                    user.isSubscriberOrPremium ? Color.yellow : Color.green.opacity(0.18)
                                )
                            )
                    }

                    Spacer()
                }

                if let info = viewModel.infoMessage {
                    Text(info)
                        .font(.caption)
                        .foregroundColor(.green)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Account Actions
                VStack(spacing: 10) {
                    Button {
                        Task { await viewModel.refreshAccount() }
                    } label: {
                        HStack {
                            if viewModel.isRefreshingProfile {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                    .scaleEffect(0.85)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(L10n.accountRefresh)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.12)))
                    }
                    .macPlainButtonStyle()
                    .disabled(viewModel.isRefreshingProfile || viewModel.isLoggingOut)

                    HStack(spacing: 10) {
                        Button {
                            Task { await viewModel.signOut(scope: "local") }
                        } label: {
                            Text(L10n.accountSignOut)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.75)))
                        }
                        .macPlainButtonStyle()
                        .disabled(viewModel.isLoggingOut)

                        Button {
                            Task { await viewModel.signOut(scope: "everywhere") }
                        } label: {
                            Text(L10n.accountSignOutAll)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.red.opacity(0.7), lineWidth: 1)
                                )
                        }
                        .macPlainButtonStyle()
                        .disabled(viewModel.isLoggingOut)
                    }
                }
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.11)))

            // Active Sessions Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L10n.accountActiveSessions)
                        .font(.headline)
                        .foregroundColor(.white)

                    Spacer()

                    if let maxCount = viewModel.maxActiveSessions, maxCount > 0 {
                        Text("\(viewModel.activeSessions.count)/\(maxCount)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white.opacity(0.6))
                    }

                    if viewModel.isLoadingSessions {
                        ProgressView()
                            .scaleEffect(0.8)
                    }
                }

                if viewModel.activeSessions.isEmpty && !viewModel.isLoadingSessions {
                    Text(L10n.accountNoActiveSessions)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                } else {
                    ForEach(viewModel.activeSessions) { session in
                        HStack(spacing: 12) {
                            #if os(macOS)
                            Image(systemName: session.isCurrent == true ? "laptopcomputer" : "iphone")
                                .foregroundColor(session.isCurrent == true ? .green : .white.opacity(0.7))
                            #else
                            Image(systemName: session.isCurrent == true ? "iphone.radiowaves.left.and.right" : "desktopcomputer")
                                .foregroundColor(session.isCurrent == true ? .green : .white.opacity(0.7))
                            #endif

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(session.displayLabel)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)

                                    if session.isCurrent == true {
                                        Text(L10n.accountCurrentDevice)
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.green.opacity(0.18)))
                                    }
                                }

                                if let lastSeen = session.lastRefreshedAt ?? session.firstSeenAt, !lastSeen.isEmpty {
                                    Text(lastSeen)
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.5))
                                }
                            }

                            Spacer()

                            if session.isCurrent != true {
                                Button {
                                    Task { await viewModel.revokeSession(session) }
                                } label: {
                                    if viewModel.revokingSessionHandle == session.sessionHandle {
                                        ProgressView()
                                            .scaleEffect(0.75)
                                    } else {
                                        Text(L10n.accountRevoke)
                                            .font(.caption.bold())
                                            .foregroundColor(.red)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.15)))
                                    }
                                }
                                .macPlainButtonStyle()
                                .disabled(viewModel.revokingSessionHandle != nil)
                            }
                        }
                        .padding(.vertical, 6)
                        if session.id != viewModel.activeSessions.last?.id {
                            Divider().background(Color.white.opacity(0.1))
                        }
                    }

                    if viewModel.otherActiveSessionsCount > 0 {
                        Button {
                            Task { await viewModel.logoutOtherDevices() }
                        } label: {
                            Text(L10n.accountSignOutOthers)
                                .font(.caption.bold())
                                .foregroundColor(.yellow)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.yellow.opacity(0.12)))
                        }
                        .macPlainButtonStyle()
                        .padding(.top, 4)
                    }
                }
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.11)))
        }
    }

    private func planBadgeText(for user: IdlixUser) -> String {
        if let label = user.planDisplayLabel, !label.isEmpty {
            return label
        }
        return user.isSubscriberOrPremium ? "IDLIX+ / Premium" : "Free Member"
    }
}
