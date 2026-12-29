import SwiftUI

/// The fixed colour and symbol of a deployment target, the same wherever it is named.
/// The name is always written beside it, so the colour is never the only sign.
struct EnvironmentIdentity {
    let name: String
    let symbol: String
    let color: Color

    init(_ branch: String) {
        name = branch.uppercased()
        switch branch.lowercased() {
        case "dev": (symbol, color) = ("hammer.fill", AppPalette.blue)
        case "qc": (symbol, color) = ("checklist", AppPalette.purple)
        case "uat": (symbol, color) = ("person.crop.circle.badge.checkmark", AppPalette.teal)
        case "demo": (symbol, color) = ("play.rectangle.fill", AppPalette.amber)
        case "prod", "production", "main", "master": (symbol, color) = ("exclamationmark.shield.fill", AppPalette.red)
        default: (symbol, color) = ("shippingbox.fill", AppPalette.inkMuted)
        }
    }
}

struct EnvironmentTile: View {
    let identity: EnvironmentIdentity
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: identity.symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(identity.color)
            .frame(width: size, height: size)
            .background(identity.color.opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Target of a deployment inside a line of text.
struct EnvironmentBadge: View {
    let identity: EnvironmentIdentity

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: identity.symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(identity.color)
                .accessibilityHidden(true)
            Text(identity.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(AppPalette.ink)
        }
        .padding(.horizontal, Space.s).frame(height: 22)
        .background(identity.color.opacity(0.13), in: Capsule())
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
