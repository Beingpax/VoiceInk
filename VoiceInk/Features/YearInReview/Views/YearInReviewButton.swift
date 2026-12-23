import SwiftData
import SwiftUI

struct YearInReviewButton: View {
    let year: Int
    let container: ModelContainer

    @State private var presenter = YearInReviewPresenter.shared

    var body: some View {
        Button {
            presenter.present(year: year, container: container)
        } label: {
            YearInReviewButtonLabel(year: year, isPreparing: presenter.isPreparing)
        }
        .buttonStyle(.plain)
        .disabled(presenter.isPreparing)
        .help("Look back at everything you said in \(String(year))")
        .fixedSize()
    }
}

private struct YearInReviewButtonLabel: View {
    let year: Int
    let isPreparing: Bool

    private static let yearColors = LinearGradient(
        colors: [AppTheme.Dashboard.accentText, AppTheme.Dashboard.pink, AppTheme.Dashboard.coral],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        HStack(spacing: 10) {
            Text(verbatim: String(year))
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(Self.yearColors)
            Text("Year Wrapped")
                .foregroundStyle(AppTheme.Text.primary)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(AppTheme.Text.muted)
                .opacity(isPreparing ? 0 : 1)
                .overlay { if isPreparing { ProgressView().controlSize(.mini) } }
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .background(
            shape
                .fill(AppTheme.GroupedCard.fill)
                .overlay(shape.strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1))
                .shadow(color: AppTheme.GroupedCard.shadow, radius: 2, y: 1)
        )
        .contentShape(shape)
    }
}
