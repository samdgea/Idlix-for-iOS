import SwiftUI

public enum SecureStreamPhase: Equatable, Sendable {
    case connecting
    case countdown(remaining: Int, total: Int)
    case verifying
    case claiming
}

public struct SecureStreamLoadingView: View {
    public let title: String
    public let backdropUrl: String?
    public let phase: SecureStreamPhase
    public let onCancel: () -> Void

    @State private var pulseScale: CGFloat = 1.0
    @State private var spinRotation: Double = 0

    public init(
        title: String,
        backdropUrl: String? = nil,
        phase: SecureStreamPhase,
        onCancel: @escaping () -> Void
    ) {
        self.title = title
        self.backdropUrl = backdropUrl
        self.phase = phase
        self.onCancel = onCancel
    }

    private var countdownProgress: CGFloat {
        switch phase {
        case .countdown(let remaining, let total):
            guard total > 0 else { return 0 }
            let elapsed = CGFloat(max(0, total - remaining))
            return min(max(elapsed / CGFloat(total), 0.04), 1.0)
        case .connecting:
            return 0.0
        case .verifying, .claiming:
            return 1.0
        }
    }

    private var activeStepIndex: Int {
        switch phase {
        case .connecting: return 0
        case .countdown: return 1
        case .verifying, .claiming: return 2
        }
    }

    private var statusHeadline: String {
        switch phase {
        case .connecting:
            return "Menghubungkan ke server..."
        case .countdown(let remaining, _):
            return "Memulai dalam \(remaining) detik"
        case .verifying:
            return "Menunggu verifikasi keamanan..."
        case .claiming:
            return "Menyiapkan stream HLS..."
        }
    }

    private var statusSubtext: String {
        switch phase {
        case .connecting:
            return "Meminta sesi pemutaran aman"
        case .countdown:
            return "Mohon tunggu sebentar hingga sesi aman terbuka"
        case .verifying:
            return "Selesaikan verifikasi untuk melanjutkan pemutaran"
        case .claiming:
            return "Mengambil kualitas video terbaik untuk perangkat Anda"
        }
    }

    public var body: some View {
        ZStack {
            // Dimmed & blurred backdrop
            Color(white: 0.05).ignoresSafeArea()

            if let backdropUrl, !backdropUrl.isEmpty {
                CachedAsyncImage(url: backdropUrl) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .ignoresSafeArea()
                        .blur(radius: 26)
                        .opacity(0.28)
                } placeholder: {
                    EmptyView()
                }
            }

            LinearGradient(
                colors: [
                    Color.black.opacity(0.75),
                    Color(white: 0.05).opacity(0.88),
                    Color.black.opacity(0.95)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()

                // Badge
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .font(.caption.bold())
                        .foregroundColor(.yellow)
                    Text("LOADING SECURE STREAM")
                        .font(.caption.bold())
                        .tracking(1.4)
                        .foregroundColor(.yellow)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.yellow.opacity(0.14))
                        .overlay(Capsule().stroke(Color.yellow.opacity(0.35), lineWidth: 1))
                )

                // Title
                if !title.isEmpty {
                    Text(title)
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 28)
                }

                // Countdown / Indeterminate Ring
                ZStack {
                    // Subtle outer pulse
                    Circle()
                        .stroke(Color.yellow.opacity(0.12), lineWidth: 1)
                        .frame(width: 164, height: 164)
                        .scaleEffect(pulseScale)

                    // Base track
                    Circle()
                        .stroke(Color.white.opacity(0.12), lineWidth: 8)
                        .frame(width: 136, height: 136)

                    switch phase {
                    case .countdown(let remaining, _):
                        Circle()
                            .trim(from: 0, to: countdownProgress)
                            .stroke(
                                AngularGradient(
                                    colors: [Color.yellow.opacity(0.55), Color.yellow, Color.orange],
                                    center: .center
                                ),
                                style: StrokeStyle(lineWidth: 8, lineCap: .round)
                            )
                            .frame(width: 136, height: 136)
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.45), value: countdownProgress)

                        VStack(spacing: 2) {
                            Text("\(remaining)")
                                .font(.system(size: 46, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)
                                .contentTransition(.numericText(countsDown: true))
                            Text("detik")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.65))
                        }

                    case .connecting, .verifying, .claiming:
                        Circle()
                            .trim(from: 0, to: 0.32)
                            .stroke(
                                Color.yellow,
                                style: StrokeStyle(lineWidth: 8, lineCap: .round)
                            )
                            .frame(width: 136, height: 136)
                            .rotationEffect(.degrees(spinRotation))
                            .onAppear {
                                spinRotation = 0
                                withAnimation(.linear(duration: 1.0).repeatForever(autoreverses: false)) {
                                    spinRotation = 360
                                }
                            }

                        Image(systemName: phase == .verifying ? "checkmark.shield.fill" : "play.tv.fill")
                            .font(.system(size: 36))
                            .foregroundColor(.yellow)
                    }
                }
                .padding(.vertical, 6)

                // Status Texts
                VStack(spacing: 6) {
                    Text(statusHeadline)
                        .font(.headline)
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)

                    Text(statusSubtext)
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.68))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }

                // 3-Step Indicator
                HStack(spacing: 8) {
                    stepPill(index: 0, label: "Sesi")
                    stepConnector(filled: activeStepIndex >= 1)
                    stepPill(index: 1, label: "Antrean")
                    stepConnector(filled: activeStepIndex >= 2)
                    stepPill(index: 2, label: "Stream")
                }
                .padding(.top, 4)

                Spacer()

                // Cancel Button
                Button(action: onCancel) {
                    HStack(spacing: 8) {
                        Image(systemName: "xmark")
                            .font(.subheadline.bold())
                        Text("Batal")
                            .font(.subheadline.bold())
                    }
                    .foregroundColor(.white.opacity(0.9))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    )
                }
                .macPlainButtonStyle()
                .padding(.bottom, 36)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                pulseScale = 1.08
            }
        }
    }

    private func stepPill(index: Int, label: String) -> some View {
        let isCompleted = index < activeStepIndex
        let isCurrent = index == activeStepIndex

        return HStack(spacing: 4) {
            if isCompleted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundColor(.yellow)
            } else {
                Circle()
                    .fill(isCurrent ? Color.yellow : Color.white.opacity(0.25))
                    .frame(width: 6, height: 6)
            }
            Text(label)
                .font(.caption2.weight(isCurrent ? .bold : .medium))
                .foregroundColor(isCurrent || isCompleted ? .white : .white.opacity(0.5))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(isCurrent ? Color.yellow.opacity(0.18) : Color.white.opacity(0.07))
        )
    }

    private func stepConnector(filled: Bool) -> some View {
        Rectangle()
            .fill(filled ? Color.yellow.opacity(0.6) : Color.white.opacity(0.18))
            .frame(width: 18, height: 1.5)
    }
}
