import SwiftUI

/// The trial's days left and the way to Pro, shown above the story until VoiceInk is licensed.
struct DashboardTrialStrip: View {
    let licenseState: LicenseViewModel.LicenseState
    let onEnterKey: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                DashboardHomeTileLabel("Trial")

                headline
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .tracking(-0.9)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
            }

            Spacer(minLength: 16)

            HStack(spacing: 8) {
                Button(action: onEnterKey) {
                    Label("I have a key", systemImage: "key.fill")
                }
                .buttonStyle(ProPillButtonStyle(kind: .secondary, height: 34))

                Button {
                    LicenseViewModel.shared.openPurchaseLink()
                } label: {
                    HStack(spacing: 6) {
                        Text("Buy VoiceInk Pro")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                }
                .buttonStyle(ProPillButtonStyle(kind: .primary, height: 34))
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(AppGroupedCardBackground(cornerRadius: AppTheme.Dashboard.tileRadius))
    }

    @ViewBuilder
    private var headline: some View {
        switch licenseState {
        case .trial(let daysRemaining):
            // Turns amber for the last two days.
            Text("\(daysRemaining) days left.")
                .foregroundStyle(daysRemaining <= 2 ? AppTheme.Dashboard.amber : AppTheme.Text.primary)
        case .trialExpired:
            Text("Trial's over.")
        case .unlicensed, .licensed:
            Text("Get VoiceInk Pro.")
        }
    }
}
