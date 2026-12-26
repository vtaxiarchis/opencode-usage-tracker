import SwiftUI
import OpenCodeUsageCore

/// Colors sampled from opencode.ai.
///
/// The site defines every color as a `light-dark()` pair (or a `--v2-*` token
/// with light/dark variants). Both sets live here as plain colors; the active
/// palette is chosen from the Appearance setting, so text and backgrounds can
/// never end up mismatched.
struct Palette {
    let background: Color
    let surface: Color
    let raised: Color
    let overlay: Color

    let text: Color
    let muted: Color
    let faint: Color

    let accent: Color
    let go: Color

    let success: Color
    let warning: Color
    let danger: Color

    let border: Color
    let chart: [Color]

    func separator() -> some View {
        Rectangle()
            .fill(border)
            .frame(height: 1)
    }

    static func resolved(appearance: String, systemScheme: ColorScheme) -> Palette {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return systemScheme == .dark ? .dark : .light
        }
    }

    static let light = Palette(
        background: Color(hex: 0xFBFBFB),
        surface: Color(hex: 0xFFFFFF),
        raised: Color(hex: 0xF5F5F5),
        overlay: Color(hex: 0xEEEEEE),
        text: Color(hex: 0x161616),
        muted: Color(hex: 0x5C5C5C),
        faint: Color(hex: 0x888888),
        accent: Color(hex: 0x3B5CF6),
        go: Color(hex: 0x3B5CF6),
        success: Color(hex: 0x198B43),
        warning: Color(hex: 0xCB9F34),
        danger: Color(hex: 0xB82D35),
        border: Color.black.opacity(0.10),
        chart: [0x0B34F4, 0x623BE2, 0x007D9B, 0x2EAF5A, 0xAC8833, 0x97252B].map { Color(hex: $0) }
    )

    static let dark = Palette(
        background: Color(hex: 0x0C0C0C),
        surface: Color(hex: 0x161616),
        raised: Color(hex: 0x1A1A1A),
        overlay: Color(hex: 0x242424),
        text: Color(hex: 0xFAFAFA),
        muted: Color(hex: 0x8F8F8F),
        faint: Color(hex: 0x6A6A6A),
        accent: Color(hex: 0x6B8FFF),
        go: Color(hex: 0xA7BFD6),
        success: Color(hex: 0x6BD586),
        warning: Color(hex: 0xF2CF76),
        danger: Color(hex: 0xF17471),
        border: Color.white.opacity(0.10),
        chart: [0x7698FD, 0x9E99F7, 0x65D9EB, 0x6BD586, 0xF2CF76, 0xF17471].map { Color(hex: $0) }
    )
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
