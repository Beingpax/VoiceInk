import SwiftUI

extension View {
    func appTextField() -> some View {
        modifier(AppTextFieldStyle())
    }
}

private struct AppTextFieldStyle: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 9)
            .frame(minHeight: 26)
            .background(shape.fill(AppTheme.Surface.subtle))
            .overlay(shape.strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
    }
}
