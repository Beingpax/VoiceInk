import SwiftUI

struct ProBadge: View {
    var body: some View {
        Text("PRO")
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(AppTheme.Text.onAccent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.small)
                    .fill(AppTheme.Status.infoStrong.opacity(0.80))
            )
    }
}

#Preview {
    ProBadge()
}
