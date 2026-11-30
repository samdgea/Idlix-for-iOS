import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public struct ColorPreset: Identifiable, Equatable, Sendable {
    public let id: UInt32
    public let argb: UInt32
    public let name: String

    public init(argb: UInt32, name: String) {
        self.id = argb
        self.argb = argb
        self.name = name
    }
}

public extension Color {
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    func toARGB(forceOpaque: Bool = false) -> UInt32 {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 1

        #if os(iOS)
        let uiColor = UIColor(self)
        if !uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var white: CGFloat = 0
            if uiColor.getWhite(&white, alpha: &a) {
                r = white
                g = white
                b = white
            }
        }
        #elseif os(macOS)
        let nsColor = NSColor(self)
        if let srgb = nsColor.usingColorSpace(.sRGB) {
            srgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        } else if let rgb = nsColor.usingColorSpace(.deviceRGB) {
            rgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        }
        #endif

        let alphaByte = forceOpaque ? UInt32(0xFF) : UInt32((max(0, min(1, a)) * 255).rounded())
        let redByte = UInt32((max(0, min(1, r)) * 255).rounded())
        let greenByte = UInt32((max(0, min(1, g)) * 255).rounded())
        let blueByte = UInt32((max(0, min(1, b)) * 255).rounded())
        return (alphaByte << 24) | (redByte << 16) | (greenByte << 8) | blueByte
    }
}

#if os(iOS)
public extension UIColor {
    convenience init(argb: UInt32) {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: a)
    }
}
#elseif os(macOS)
public extension NSColor {
    convenience init(argb: UInt32) {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: a)
    }
}
#endif

public enum ColorMath {
    public static let backgroundColorPresets: [ColorPreset] = [
        ColorPreset(argb: 0xFF000000, name: "Pure Black"),
        ColorPreset(argb: 0xFF121212, name: "Dark Charcoal"),
        ColorPreset(argb: 0xFF0B192C, name: "Deep Navy"),
        ColorPreset(argb: 0xFF0D2818, name: "Deep Forest"),
        ColorPreset(argb: 0xFF1D1128, name: "Deep Purple"),
        ColorPreset(argb: 0xFF1C130D, name: "Deep Espresso")
    ]

    public static let subtitleTextColorPresets: [ColorPreset] = [
        ColorPreset(argb: 0xFFFFFFFF, name: "Crisp White"),
        ColorPreset(argb: 0xFFFFEB3B, name: "Netflix Yellow"),
        ColorPreset(argb: 0xFF00E5FF, name: "Vivid Cyan"),
        ColorPreset(argb: 0xFF69F0AE, name: "Soft Mint"),
        ColorPreset(argb: 0xFFFFAB40, name: "Warm Amber"),
        ColorPreset(argb: 0xFFE0E0E0, name: "Light Silver")
    ]

    public static let subtitleBoxColorPresets: [ColorPreset] = [
        ColorPreset(argb: 0x00000000, name: "Transparan"),
        ColorPreset(argb: 0x80000000, name: "Hitam 50%"),
        ColorPreset(argb: 0xC0000000, name: "Hitam 75%"),
        ColorPreset(argb: 0xFF000000, name: "Hitam Solid")
    ]

    public static func forceOpaque(_ argb: UInt32) -> UInt32 {
        argb | 0xFF000000
    }

    public static func hexToARGB(_ hex: String) -> UInt32? {
        var cleanHex = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleanHex.hasPrefix("#") {
            cleanHex.removeFirst()
        }

        var value: UInt64 = 0
        guard Scanner(string: cleanHex).scanHexInt64(&value) else {
            return nil
        }

        switch cleanHex.count {
        case 6:
            return UInt32(0xFF000000 | (value & 0x00FFFFFF))
        case 8:
            // Format: AARRGGBB (matches Android ARGB)
            return UInt32(value & 0xFFFFFFFF)
        default:
            return nil
        }
    }

    public static func hexToColor(_ hex: String, defaultColor: Color = .white) -> Color {
        guard let argb = hexToARGB(hex) else { return defaultColor }
        return Color(argb: argb)
    }

    public static func argbToHex(_ argb: UInt32, includeAlpha: Bool = true) -> String {
        if includeAlpha {
            return String(format: "#%08X", argb)
        } else {
            return String(format: "#%06X", argb & 0x00FFFFFF)
        }
    }

    public static func colorToHex(_ color: Color, includeAlpha: Bool = false) -> String {
        argbToHex(color.toARGB(forceOpaque: !includeAlpha), includeAlpha: includeAlpha)
    }
}
