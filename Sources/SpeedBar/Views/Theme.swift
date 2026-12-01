import SwiftUI

enum Theme {
    static let download: [Color] = [Color(red: 0.36, green: 0.93, blue: 0.98), Color(red: 0.18, green: 0.52, blue: 1.0)]
    static let upload: [Color] = [Color(red: 0.72, green: 0.48, blue: 1.0), Color(red: 1.0, green: 0.38, blue: 0.68)]
    static let idle: [Color] = [Color.secondary.opacity(0.5), Color.secondary.opacity(0.5)]

    static var downloadTint: Color { download[1] }
    static var uploadTint: Color { upload[1] }
}

/// Subtle inset card used inside the glass popover.
struct InsetCard: ViewModifier {
    var highlight: Color?
    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(highlight?.opacity(0.55) ?? .primary.opacity(0.06), lineWidth: highlight == nil ? 0.5 : 1)
            }
    }
}

extension View {
    func insetCard(highlight: Color? = nil) -> some View { modifier(InsetCard(highlight: highlight)) }
}
