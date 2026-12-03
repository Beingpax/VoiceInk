import SwiftUI

struct DictationEmptyState<Preview: View>: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey? = nil
    @ViewBuilder let preview: () -> Preview

    var body: some View {
        VStack(spacing: 24) {
            preview()
                .frame(maxWidth: 440)
                .mask {
                    LinearGradient(colors: [.black, .black.opacity(0.1)], startPoint: .top, endPoint: .bottom)
                }
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                if let message {
                    Text(message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 340)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
