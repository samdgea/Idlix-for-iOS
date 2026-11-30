import SwiftUI
import WebKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public struct TurnstileVerificationSheet: View {
    public let challenge: PlaybackVerificationChallenge
    public let onResult: (String?) -> Void

    @State private var reloadNonce: Int = 0
    @State private var isLoadingWidget: Bool = true
    @State private var widgetError: String? = nil
    @State private var hasDeliveredResult: Bool = false

    public init(
        challenge: PlaybackVerificationChallenge,
        onResult: @escaping (String?) -> Void
    ) {
        self.challenge = challenge
        self.onResult = onResult
    }

    private func finishOnce(with token: String?) {
        guard !hasDeliveredResult else { return }
        hasDeliveredResult = true
        onResult(token)
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.10, green: 0.10, blue: 0.10).ignoresSafeArea()

                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 38))
                            .foregroundColor(.yellow)

                        Text("Verifikasi Keamanan")
                            .font(.title3.bold())
                            .foregroundColor(.white)

                        Text("Selesaikan verifikasi Cloudflare Turnstile di bawah ini untuk memulai pemutaran video.")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.72))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .padding(.top, 16)

                    ZStack {
                        TurnstileWebView(
                            challenge: challenge,
                            reloadNonce: reloadNonce,
                            onLoaded: {
                                isLoadingWidget = false
                            },
                            onTokenReceived: { token in
                                finishOnce(with: token)
                            },
                            onErrorReceived: { code in
                                isLoadingWidget = false
                                if code.contains("200100") {
                                    widgetError = "Gagal memuat verifikasi (200100). Pastikan jam perangkat otomatis/sinkron, lalu tekan Coba Lagi."
                                } else if code == "token_expired" {
                                    widgetError = "Token verifikasi kedaluwarsa. Silakan tekan Coba Lagi."
                                } else {
                                    widgetError = "Verifikasi gagal (\(code)). Silakan tekan Coba Lagi."
                                }
                            }
                        )
                        .frame(height: 120)
                        .frame(maxWidth: .infinity)
                        .background(Color(red: 0.10, green: 0.10, blue: 0.10))
                        .cornerRadius(12)

                        if isLoadingWidget {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .yellow))
                                .scaleEffect(1.2)
                        }
                    }
                    .padding(.horizontal, 16)

                    if let widgetError {
                        Text(widgetError)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }

                    HStack(spacing: 12) {
                        Button(action: {
                            widgetError = nil
                            isLoadingWidget = true
                            reloadNonce += 1
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                Text("Coba Lagi")
                            }
                            .font(.subheadline.bold())
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.yellow))
                        }
                        .macPlainButtonStyle()

                        Button(action: {
                            finishOnce(with: nil)
                        }) {
                            Text("Batal")
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.14)))
                        }
                        .macPlainButtonStyle()
                    }
                    .padding(.horizontal, 20)

                    Spacer()
                }
            }
            .inlineNavigationBarTitleDisplayMode()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") {
                        finishOnce(with: nil)
                    }
                    .foregroundColor(.yellow)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            finishOnce(with: nil)
        }
    }
}

private final class WeakTurnstileMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

#if os(iOS)
private struct TurnstileWebView: UIViewRepresentable {
    let challenge: PlaybackVerificationChallenge
    let reloadNonce: Int
    let onLoaded: () -> Void
    let onTokenReceived: (String) -> Void
    let onErrorReceived: (String) -> Void

    static let handlerName = "idlixTurnstile"

    func makeCoordinator() -> TurnstileWebViewCoordinator {
        TurnstileWebViewCoordinator(
            onLoaded: onLoaded,
            onTokenReceived: onTokenReceived,
            onErrorReceived: onErrorReceived
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = TurnstileWebViewSupport.makeConfiguredWebView(coordinator: context.coordinator)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1.0)
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = UIColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1.0)

        context.coordinator.lastLoadedNonce = reloadNonce
        TurnstileWebViewSupport.loadWidget(into: webView, challenge: challenge, reloadNonce: reloadNonce)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        TurnstileWebViewSupport.update(
            webView: uiView,
            coordinator: context.coordinator,
            challenge: challenge,
            reloadNonce: reloadNonce,
            onLoaded: onLoaded,
            onTokenReceived: onTokenReceived,
            onErrorReceived: onErrorReceived
        )
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: TurnstileWebViewCoordinator) {
        TurnstileWebViewSupport.dismantle(webView: uiView)
    }
}
#elseif os(macOS)
private struct TurnstileWebView: NSViewRepresentable {
    let challenge: PlaybackVerificationChallenge
    let reloadNonce: Int
    let onLoaded: () -> Void
    let onTokenReceived: (String) -> Void
    let onErrorReceived: (String) -> Void

    static let handlerName = "idlixTurnstile"

    func makeCoordinator() -> TurnstileWebViewCoordinator {
        TurnstileWebViewCoordinator(
            onLoaded: onLoaded,
            onTokenReceived: onTokenReceived,
            onErrorReceived: onErrorReceived
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = TurnstileWebViewSupport.makeConfiguredWebView(coordinator: context.coordinator)
        webView.setValue(false, forKey: "drawsBackground")
        webView.underPageBackgroundColor = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.10, alpha: 1.0)

        context.coordinator.lastLoadedNonce = reloadNonce
        TurnstileWebViewSupport.loadWidget(into: webView, challenge: challenge, reloadNonce: reloadNonce)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        TurnstileWebViewSupport.update(
            webView: nsView,
            coordinator: context.coordinator,
            challenge: challenge,
            reloadNonce: reloadNonce,
            onLoaded: onLoaded,
            onTokenReceived: onTokenReceived,
            onErrorReceived: onErrorReceived
        )
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: TurnstileWebViewCoordinator) {
        TurnstileWebViewSupport.dismantle(webView: nsView)
    }
}
#endif

private enum TurnstileWebViewSupport {
    static let handlerName = "idlixTurnstile"

    @MainActor
    static func makeConfiguredWebView(coordinator: TurnstileWebViewCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .default()

        let weakHandler = WeakTurnstileMessageHandler(delegate: coordinator)
        config.userContentController.add(weakHandler, name: handlerName)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        return webView
    }

    @MainActor
    static func update(
        webView: WKWebView,
        coordinator: TurnstileWebViewCoordinator,
        challenge: PlaybackVerificationChallenge,
        reloadNonce: Int,
        onLoaded: @escaping () -> Void,
        onTokenReceived: @escaping (String) -> Void,
        onErrorReceived: @escaping (String) -> Void
    ) {
        coordinator.onLoaded = onLoaded
        coordinator.onTokenReceived = onTokenReceived
        coordinator.onErrorReceived = onErrorReceived

        if coordinator.lastLoadedNonce != reloadNonce {
            coordinator.lastLoadedNonce = reloadNonce
            coordinator.resetDeliveryFlag()
            loadWidget(into: webView, challenge: challenge, reloadNonce: reloadNonce)
        }
    }

    @MainActor
    static func dismantle(webView: WKWebView) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: handlerName)
        webView.navigationDelegate = nil
        webView.stopLoading()
    }

    @MainActor
    static func loadWidget(into webView: WKWebView, challenge: PlaybackVerificationChallenge, reloadNonce: Int) {
        let cleanOrigin = challenge.originUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let originNoSlash = cleanOrigin.hasSuffix("/") ? String(cleanOrigin.dropLast()) : cleanOrigin
        let baseURL = URL(string: "\(originNoSlash)/") ?? URL(string: "\(ApiClient.defaultOrigin)/")
        let html = buildTurnstileHTML(
            siteKey: challenge.siteKey,
            action: challenge.action.isEmpty ? "play" : challenge.action,
            nonce: reloadNonce
        )

        let did = ApiClient.shared.deviceId
        if let baseURL, let host = baseURL.host, !did.isEmpty {
            var props: [HTTPCookiePropertyKey: Any] = [
                .domain: host,
                .path: "/",
                .name: "did",
                .value: did,
                .expires: Date().addingTimeInterval(60 * 60 * 24 * 30)
            ]
            if baseURL.scheme?.lowercased() == "https" {
                props[.secure] = "TRUE"
            }
            if let cookie = HTTPCookie(properties: props) {
                webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) {
                    webView.loadHTMLString(html, baseURL: baseURL)
                }
                return
            }
        }

        webView.loadHTMLString(html, baseURL: baseURL)
    }

    private static func jsonStringLiteral(_ value: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
           let arrayStr = String(data: data, encoding: .utf8),
           arrayStr.count >= 2 {
            return String(arrayStr.dropFirst().dropLast())
        }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func buildTurnstileHTML(siteKey: String, action: String, nonce: Int) -> String {
        let siteKeyJson = jsonStringLiteral(siteKey)
        let actionJson = jsonStringLiteral(action)
        let cacheBust = "\(Int(Date().timeIntervalSince1970))_\(nonce)"

        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta name="viewport" content="width=device-width, initial-scale=1.0" />
          <style>
            html, body {
              margin: 0; padding: 0;
              background: #1A1A1A;
              display: flex; align-items: center; justify-content: center;
              min-height: 100%; overflow: hidden;
            }
            #turnstile-container {
              display: flex; align-items: center; justify-content: center;
            }
          </style>
          <script>
            window.onTurnstileReady = function() {
              try {
                if (!window.turnstile) {
                  window.webkit.messageHandlers.idlixTurnstile.postMessage({ type: "error", value: "turnstile_unavailable" });
                  return;
                }
                var delivered = false;
                var deliverToken = function(token) {
                  if (delivered || !token) return;
                  delivered = true;
                  window.webkit.messageHandlers.idlixTurnstile.postMessage({ type: "token", value: token });
                };
                var widgetId = window.turnstile.render("#turnstile-container", {
                  sitekey: \(siteKeyJson),
                  action: \(actionJson),
                  theme: "dark",
                  appearance: "always",
                  callback: function(token) {
                    deliverToken(token);
                  },
                  "error-callback": function(code) {
                    window.webkit.messageHandlers.idlixTurnstile.postMessage({ type: "error", value: String(code || "turnstile_error") });
                  },
                  "expired-callback": function() {
                    window.webkit.messageHandlers.idlixTurnstile.postMessage({ type: "error", value: "token_expired" });
                  }
                });
                var pollTimer = setInterval(function() {
                  if (delivered) { clearInterval(pollTimer); return; }
                  try {
                    var resp = window.turnstile && window.turnstile.getResponse ? window.turnstile.getResponse(widgetId) : "";
                    if (resp) { clearInterval(pollTimer); deliverToken(resp); }
                  } catch (_) {}
                }, 400);
              } catch (e) {
                window.webkit.messageHandlers.idlixTurnstile.postMessage({ type: "error", value: String(e && e.message ? e.message : "render_error") });
              }
            };
          </script>
          <script src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=onTurnstileReady&_cb=\(cacheBust)"
                  async defer
                  onerror="window.webkit.messageHandlers.idlixTurnstile.postMessage({ type: 'error', value: 'script_load_failed' })"></script>
        </head>
        <body>
          <div id="turnstile-container"></div>
        </body>
        </html>
        """
    }
}

private final class TurnstileWebViewCoordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var onLoaded: () -> Void
    var onTokenReceived: (String) -> Void
    var onErrorReceived: (String) -> Void
    var lastLoadedNonce: Int = -1
    private var tokenDelivered = false

    init(
        onLoaded: @escaping () -> Void,
        onTokenReceived: @escaping (String) -> Void,
        onErrorReceived: @escaping (String) -> Void
    ) {
        self.onLoaded = onLoaded
        self.onTokenReceived = onTokenReceived
        self.onErrorReceived = onErrorReceived
    }

    func resetDeliveryFlag() {
        tokenDelivered = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async { [weak self] in
            self?.onLoaded()
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == TurnstileWebViewSupport.handlerName,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            return
        }

        let value = (body["value"] as? String) ?? ""
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch type {
            case "token":
                guard !self.tokenDelivered, !value.isEmpty else { return }
                self.tokenDelivered = true
                self.onTokenReceived(value)
            case "error":
                self.onErrorReceived(value.isEmpty ? "turnstile_error" : value)
            default:
                break
            }
        }
    }
}
