import SwiftUI

enum GPType {
    static let overview = Font.system(size: 26, weight: .semibold)
    static let metric = Font.system(size: 26, weight: .semibold).monospacedDigit()
    static let title = Font.system(size: 22, weight: .semibold)
    static let inspector = Font.system(size: 17, weight: .semibold)
    static let section = Font.system(size: 15, weight: .semibold)
    static let row = Font.system(size: 13, weight: .medium)
    static let body = Font.system(size: 13)
    static let control = Font.system(size: 13, weight: .medium)
    static let meta = Font.system(size: 12)
    static let caption = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 12, design: .monospaced)
}

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    /// Inside a card, and the gap between groups.
    static let page: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

enum Radius {
    static let key: CGFloat = 5
    static let control: CGFloat = 8
    static let selection: CGFloat = 9
    static let card: CGFloat = 14
    static let band: CGFloat = 20
    static let login: CGFloat = 24
}
