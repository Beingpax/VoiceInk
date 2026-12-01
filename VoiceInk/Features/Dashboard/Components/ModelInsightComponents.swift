import Foundation
import SwiftUI

struct ModelDetailActionLabel: View {
    let title: LocalizedStringKey
    var icon: String = "chevron.right"

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .lineLimit(1)

            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .bold))
                .offset(x: isHovered ? 2 : 0)
        }
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(AppTheme.Dashboard.accentText)
        .opacity(isHovered ? 0.8 : 1)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering }
        }
    }
}

struct InsightEmptyState: View {
    let title: LocalizedStringKey
    let icon: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.secondary)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
    }
}

extension ModelInsightKind {
    var localizedTitle: String {
        switch self {
        case .transcription:
            return String(localized: "Transcription")
        case .enhancement:
            return String(localized: "Enhancement")
        }
    }
}
