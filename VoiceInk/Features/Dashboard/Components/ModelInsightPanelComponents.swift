import SwiftUI

struct ModelInsightPanelHeader: View {
    let title: LocalizedStringKey
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))

            Spacer()

            GlassCloseButton(action: onClose)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }
}

struct ModelInsightPanelEmptyState: View {
    let title: LocalizedStringKey

    var body: some View {
        AppEmptyState(systemImage: "chart.bar.xaxis", title: title)
            .frame(maxHeight: .infinity)
    }
}
