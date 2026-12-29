import AppKit
import SwiftUI

/// Semantic colours. Neutrals carry the interface; blue marks what can be acted on and what
/// is moving. Every text colour reaches 4.5:1 on every ordinary background of its
/// appearance, and gets stronger when Increase Contrast is on.
enum AppPalette {
    static let blue = dynamic(light: 0x3A54DB, dark: 0x9DB4FF)
    static let mint = dynamic(light: 0x0A6E4C, dark: 0x4ADEA5)    // Added/New
    static let amber = dynamic(light: 0x8F4E00, dark: 0xF8BC4A)   // Modified
    static let red = dynamic(light: 0xBC2B3B, dark: 0xFF9A9A)     // Deleted/Conflicted
    static let purple = dynamic(light: 0x6D42C7, dark: 0xBFA8FF)  // Untracked
    static let teal = dynamic(light: 0x0B6577, dark: 0x67D3E3)    // Renamed

    /// Filled controls and badges, always under `onFill`.
    static let accentFill = dynamic(light: 0x4361EE, dark: 0x4664F0)
    static let accentHover = dynamic(light: 0x3853DC, dark: 0x4B68F0)
    static let accentDown = dynamic(light: 0x2F47C2, dark: 0x3B57DA)
    static let dangerFill = dynamic(light: 0xC83445, dark: 0xCB3D4D)
    static let onFill = dynamic(light: 0xFFFFFF, dark: 0xFFFFFF)
    static let switchOn = dynamic(light: 0x4361EE, dark: 0x4664F0)

    /// Source list, then the page, then cards, inputs and inspected content.
    static let ground = dynamic(light: 0xEEF0F6, dark: 0x15161A)
    static let canvas = dynamic(light: 0xF6F7FA, dark: 0x101114)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x191B21)
    static let raised = dynamic(light: 0xFFFFFF, dark: 0x22252D)

    static let subtleFill = dynamic(light: 0xF0F2F7, dark: 0x22252D)
    static let selected = dynamic(light: 0xE7EBFE, dark: 0x252C48)
    static let pressed = dynamic(light: 0xDEE4FC, dark: 0x2D3558)
    static let navSelected = dynamic(light: 0xDFE5FD, dark: 0x2A3150)
    static let navHover = dynamic(light: 0xE4E7F0, dark: 0x202329)
    static let warningWash = dynamic(light: 0xFEF3DD, dark: 0x30271A)
    static let errorWash = dynamic(light: 0xFDEBED, dark: 0x351F24)
    static let successWash = dynamic(light: 0xE2F6EC, dark: 0x182C25)

    static let ink = dynamic(light: 0x171A23, dark: 0xF4F5F8, lightContrast: 0x000000, darkContrast: 0xFFFFFF)
    static let inkMuted = dynamic(light: 0x5A6275, dark: 0xA3AAB8, lightContrast: 0x3A4152, darkContrast: 0xD0D5DF)
    static let inkFaint = inkMuted

    /// `stroke` carries meaning and reaches 3:1. `hairline` only separates.
    static let stroke = dynamic(light: 0x7A8295, dark: 0x7D8596, lightContrast: 0x4A5164, darkContrast: 0xB5BCCB)
    static let hairline = dynamic(light: 0xE5E8EF, dark: 0x2B2E37, lightContrast: 0x8A91A3, darkContrast: 0x757D8E)
    static let controlEdge = dynamic(light: 0xD5D9E3, dark: 0x3A3E4A, lightContrast: 0x6B7285, darkContrast: 0x939BAC)

    static let chartGood = dynamic(light: 0x4361EE, dark: 0x7C97FF)
    static let chartBad = dynamic(light: 0xD8404F, dark: 0xF87171)
    static let chartIdle = dynamic(light: 0x9AA2B4, dark: 0x6B7384)

    /// The indigo half of the sign-in card.
    static let bandStart = dynamic(light: 0x1D2458, dark: 0x181D42)
    static let bandEnd = dynamic(light: 0x3B4FC4, dark: 0x303F9C)
    static let bandInk = hex(0xFFFFFF)
    static let bandMuted = hex(0xDFE5FF)
    static let bandLine = hex(0x7CF0C3)
    static let bandWarning = hex(0xFFD28A)
    static let bandError = hex(0xFFB7BD)
    static var band: LinearGradient {
        LinearGradient(colors: [bandStart, bandEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static let scrim = hex(0x0B0C10)

    static func hex(_ value: UInt32) -> Color { Color(nsColor: srgb(value)) }

    private static func srgb(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    private static func dynamic(light: UInt32, dark: UInt32, lightContrast: UInt32? = nil,
                                darkContrast: UInt32? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
            case .some(.darkAqua): return srgb(dark)
            case .some(.accessibilityHighContrastDarkAqua): return srgb(darkContrast ?? dark)
            case .some(.accessibilityHighContrastAqua): return srgb(lightContrast ?? light)
            default: return srgb(light)
            }
        })
    }
}

/// The brand's own hues, for drawings, chart fills and gradients. Never for text.
enum Brand {
    static let primary = AppPalette.hex(0x4361EE)
    static let indigo = AppPalette.hex(0x5856D6)
    static let electric = AppPalette.hex(0x5B8CFF)
    static let mint = AppPalette.hex(0x34D399)
    static let emerald = AppPalette.hex(0x10B981)
    static let amber = AppPalette.hex(0xF59E0B)
    static let coral = AppPalette.hex(0xF87171)
    static let purple = AppPalette.hex(0xA78BFA)

    /// Progress that is really advancing.
    static let progress = LinearGradient(colors: [electric, primary, indigo], startPoint: .leading, endPoint: .trailing)
}

enum Tone {
    case neutral, info, success, warning, danger

    var color: Color {
        switch self {
        case .neutral: return AppPalette.inkMuted
        case .info: return AppPalette.blue
        case .success: return AppPalette.mint
        case .warning: return AppPalette.amber
        case .danger: return AppPalette.red
        }
    }

    /// The saturated hue of the same status, for drawings.
    var vivid: Color {
        switch self {
        case .neutral: return AppPalette.stroke
        case .info: return Brand.electric
        case .success: return Brand.emerald
        case .warning: return Brand.amber
        case .danger: return Brand.coral
        }
    }

    var wash: Color {
        switch self {
        case .neutral: return AppPalette.subtleFill
        case .info: return AppPalette.selected
        case .success: return AppPalette.successWash
        case .warning: return AppPalette.warningWash
        case .danger: return AppPalette.errorWash
        }
    }

    var symbol: String {
        switch self {
        case .neutral: return "minus.circle"
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .danger: return "xmark.octagon.fill"
        }
    }
}
