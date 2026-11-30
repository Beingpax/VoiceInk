import Foundation
import SwiftUI

struct ModelDetailActionLabel: View {
    let title: LocalizedStringKey
    var icon: String = "chevron.right"

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .lineLimit(1)

            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 12)
        .frame(height: 32)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
