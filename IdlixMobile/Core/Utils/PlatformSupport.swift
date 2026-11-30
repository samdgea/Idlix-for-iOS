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
        activeWindow?.styleMask.contains(.fullScreen) ?? false
    }

    @MainActor
    public static func toggleFullScreen() {
        activeWindow?.toggleFullScreen(nil)
    }

    @MainActor
    public static func exitFullScreenIfNeeded() {
        guard let window = activeWindow, window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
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
                .allowsHitTesting(coordinator.overlayView == nil)

            if let overlayView = coordinator.overlayView {
                overlayView
                    .id(coordinator.overlayID)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: coordinator.overlayID != nil)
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
