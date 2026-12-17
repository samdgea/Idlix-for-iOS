import SwiftUI
#if os(iOS)
import UIKit
public typealias PlatformImage = UIImage
public typealias PlatformColor = UIColor
#elseif os(macOS)
import AppKit
public typealias PlatformImage = NSImage
public typealias PlatformColor = NSColor
#endif

public extension Image {
    init(platformImage: PlatformImage) {
        #if os(iOS)
        self.init(uiImage: platformImage)
        #elseif os(macOS)
        self.init(nsImage: platformImage)
        #endif
    }
}

public extension PlatformImage {
    func jpegEncodedData(compressionQuality: CGFloat = 0.85) -> Data? {
        #if os(iOS)
        return jpegData(compressionQuality: compressionQuality)
        #elseif os(macOS)
        guard let tiff = tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: compressionQuality]
        )
        #endif
    }
}

#if os(macOS)
@MainActor
public final class MacPlayerOverlayCoordinator: ObservableObject {
    public static let shared = MacPlayerOverlayCoordinator()

    @Published public private(set) var overlayID: UUID?
    @Published public private(set) var overlayView: AnyView?

    public var isPresenting: Bool {
        overlayView != nil
    }

    private init() {}

    public func present(id: UUID, @ViewBuilder content: () -> some View) {
        overlayID = id
        overlayView = AnyView(content())
    }

    public func dismiss(id: UUID) {
        guard overlayID == id else { return }
        overlayID = nil
        overlayView = nil
    }

    public func dismissAll() {
        overlayID = nil
        overlayView = nil
    }
}

public enum MacWindowHelper {
    @MainActor
    public static var activeWindow: NSWindow? {
        NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible })
    }

    @MainActor
    public static var isFullScreen: Bool {
        isFullScreen(in: nil)
    }

    @MainActor
    public static func isFullScreen(in window: NSWindow? = nil) -> Bool {
        (window ?? activeWindow)?.styleMask.contains(.fullScreen) ?? false
    }

    @MainActor
    public static func toggleFullScreen() {
        activeWindow?.toggleFullScreen(nil)
    }

    @MainActor
    public static func exitFullScreenIfNeeded(in window: NSWindow? = nil) {
        guard let target = window ?? activeWindow, target.styleMask.contains(.fullScreen) else { return }
        target.toggleFullScreen(nil)
    }

    @MainActor
    public static func syncWindowChrome(
        for window: NSWindow?,
        isFullScreen: Bool,
        isPlayerPresented: Bool
    ) {
        guard let window = window ?? activeWindow else { return }

        let shouldHideSidebarToggle = isFullScreen || isPlayerPresented

        if let toolbar = window.toolbar {
            let shouldShowToolbar = !isPlayerPresented
            if toolbar.isVisible != shouldShowToolbar {
                toolbar.isVisible = shouldShowToolbar
            }

            for item in toolbar.items where isSidebarToggleToolbarItem(item) {
                item.isEnabled = !shouldHideSidebarToggle
                item.view?.isHidden = shouldHideSidebarToggle
            }
        }

        if let splitVC = findSplitViewController(in: window.contentViewController),
           let sidebarItem = splitVC.splitViewItems.first {
            let shouldAllowFullHeight = !isFullScreen && !isPlayerPresented
            if sidebarItem.allowsFullHeightLayout != shouldAllowFullHeight {
                sidebarItem.allowsFullHeightLayout = shouldAllowFullHeight
            }
            sidebarItem.viewController.view.isHidden = isPlayerPresented
        }
    }

    private static func isSidebarToggleToolbarItem(_ item: NSToolbarItem) -> Bool {
        if item.itemIdentifier == .toggleSidebar {
            return true
        }
        return item.itemIdentifier.rawValue.lowercased().contains("togglesidebar")
    }

    private static func findSplitViewController(in controller: NSViewController?) -> NSSplitViewController? {
        guard let controller else { return nil }
        if let splitVC = controller as? NSSplitViewController {
            return splitVC
        }
        for child in controller.children {
            if let found = findSplitViewController(in: child) {
                return found
            }
        }
        return nil
    }
}

public struct MacWindowObserver: NSViewRepresentable {
    public let onWindowResolved: (NSWindow) -> Void
    public let onFullScreenChange: (NSWindow, Bool) -> Void

    public init(
        onWindowResolved: @escaping (NSWindow) -> Void,
        onFullScreenChange: @escaping (NSWindow, Bool) -> Void
    ) {
        self.onWindowResolved = onWindowResolved
        self.onFullScreenChange = onFullScreenChange
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            onWindowResolved: onWindowResolved,
            onFullScreenChange: onFullScreenChange
        )
    }

    public func makeNSView(context: Context) -> ObserverNSView {
        let view = ObserverNSView()
        view.onWindowAttach = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    public func updateNSView(_ nsView: ObserverNSView, context: Context) {
        context.coordinator.onWindowResolved = onWindowResolved
        context.coordinator.onFullScreenChange = onFullScreenChange
        if let window = nsView.window {
            context.coordinator.attach(to: window)
        }
    }

    public final class ObserverNSView: NSView {
        var onWindowAttach: ((NSWindow) -> Void)?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                onWindowAttach?(window)
            }
        }
    }

    public final class Coordinator {
        var onWindowResolved: (NSWindow) -> Void
        var onFullScreenChange: (NSWindow, Bool) -> Void

        private weak var observedWindow: NSWindow?
        private var observers: [NSObjectProtocol] = []

        init(
            onWindowResolved: @escaping (NSWindow) -> Void,
            onFullScreenChange: @escaping (NSWindow, Bool) -> Void
        ) {
            self.onWindowResolved = onWindowResolved
            self.onFullScreenChange = onFullScreenChange
        }

        deinit {
            removeObservers()
        }

        func attach(to window: NSWindow) {
            guard observedWindow !== window else { return }
            removeObservers()
            observedWindow = window

            let center = NotificationCenter.default
            observers = [
                center.addObserver(
                    forName: NSWindow.willEnterFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    guard let self, let window else { return }
                    self.onFullScreenChange(window, true)
                },
                center.addObserver(
                    forName: NSWindow.didEnterFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    guard let self, let window else { return }
                    self.onFullScreenChange(window, true)
                },
                center.addObserver(
                    forName: NSWindow.didExitFullScreenNotification,
                    object: window,
                    queue: .main
                ) { [weak self, weak window] _ in
                    guard let self, let window else { return }
                    self.onFullScreenChange(window, false)
                }
            ]

            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.onWindowResolved(window)
            }
        }

        private func removeObservers() {
            let center = NotificationCenter.default
            for observer in observers {
                center.removeObserver(observer)
            }
            observers.removeAll()
        }
    }
}

public struct MacWindowModalHost<Content: View>: View {
    @ObservedObject private var coordinator = MacPlayerOverlayCoordinator.shared
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        ZStack {
            content
                .opacity(coordinator.isPresenting ? 0 : 1)
                .allowsHitTesting(!coordinator.isPresenting)
                .accessibilityHidden(coordinator.isPresenting)

            if let overlayView = coordinator.overlayView {
                overlayView
                    .id(coordinator.overlayID)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: coordinator.isPresenting)
    }
}

private struct MacPlayerBoolPresentationModifier<ModalContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let modalContent: () -> ModalContent
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, newValue in
                if newValue {
                    MacPlayerOverlayCoordinator.shared.present(id: token) {
                        modalContent()
                    }
                } else {
                    MacPlayerOverlayCoordinator.shared.dismiss(id: token)
                }
            }
            .onDisappear {
                if isPresented {
                    isPresented = false
                    MacPlayerOverlayCoordinator.shared.dismiss(id: token)
                }
            }
    }
}

private struct MacPlayerItemPresentationModifier<Item: Identifiable, ModalContent: View>: ViewModifier {
    @Binding var item: Item?
    let modalContent: (Item) -> ModalContent
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) { _, _ in
                if let current = item {
                    MacPlayerOverlayCoordinator.shared.present(id: token) {
                        modalContent(current)
                    }
                } else {
                    MacPlayerOverlayCoordinator.shared.dismiss(id: token)
                }
            }
            .onDisappear {
                if item != nil {
                    item = nil
                    MacPlayerOverlayCoordinator.shared.dismiss(id: token)
                }
            }
    }
}
#endif

public extension View {
    @ViewBuilder
    func inlineNavigationBarTitleDisplayMode() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func navigationBarToolbarVisibility(_ visibility: Visibility) -> some View {
        #if os(iOS)
        self.toolbar(visibility, for: .navigationBar)
        #else
        self
        #endif
    }

    @ViewBuilder
    func disableAutocapitalization() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    @ViewBuilder
    func emailKeyboardType() -> some View {
        #if os(iOS)
        self.keyboardType(.emailAddress)
        #else
        self
        #endif
    }

    @ViewBuilder
    func macPlainButtonStyle() -> some View {
        #if os(macOS)
        self.buttonStyle(.plain)
        #else
        self
        #endif
    }

    @ViewBuilder
    func adaptiveMediumSheet(macWidth: CGFloat = 460, macHeight: CGFloat = 420) -> some View {
        #if os(iOS)
        self
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        #elseif os(macOS)
        self
            .frame(minWidth: macWidth, idealWidth: macWidth, minHeight: macHeight, idealHeight: macHeight)
        #else
        self
        #endif
    }

    @ViewBuilder
    func adaptiveMediumLargeSheet(macWidth: CGFloat = 500, macHeight: CGFloat = 580) -> some View {
        #if os(iOS)
        self
            .presentationDetents([.medium, .large])
        #elseif os(macOS)
        self
            .frame(minWidth: macWidth, idealWidth: macWidth, minHeight: macHeight, idealHeight: macHeight)
        #else
        self
        #endif
    }

    @ViewBuilder
    func playerFullScreenPresentation<ModalContent: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> ModalContent
    ) -> some View {
        #if os(iOS)
        self.fullScreenCover(isPresented: isPresented, content: content)
        #elseif os(macOS)
        self.modifier(MacPlayerBoolPresentationModifier(isPresented: isPresented, modalContent: content))
        #else
        self.sheet(isPresented: isPresented, content: content)
        #endif
    }

    @ViewBuilder
    func playerFullScreenPresentation<Item: Identifiable, ModalContent: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> ModalContent
    ) -> some View {
        #if os(iOS)
        self.fullScreenCover(item: item, content: content)
        #elseif os(macOS)
        self.modifier(MacPlayerItemPresentationModifier(item: item, modalContent: content))
        #else
        self.sheet(item: item, content: content)
        #endif
    }

    @ViewBuilder
    func editorFullScreenPresentation<ModalContent: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> ModalContent
    ) -> some View {
        #if os(iOS)
        self.fullScreenCover(isPresented: isPresented, content: content)
        #elseif os(macOS)
        self.sheet(isPresented: isPresented) {
            content()
                .frame(minWidth: 760, idealWidth: 880, minHeight: 500, idealHeight: 560)
        }
        #else
        self.sheet(isPresented: isPresented, content: content)
        #endif
    }
}
