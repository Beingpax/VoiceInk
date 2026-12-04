import AppKit
import SwiftUI

/// The last step, built from the Pro page's card, benefits and pills.
struct OnboardingLicenseScreen: View {
    @ObservedObject var licenseViewModel: LicenseViewModel
    @Binding var licenseKeyDraft: String

    let onBack: () -> Void
    let onPurchase: () -> Void
    let onStartTrial: () -> Void
    let onActivate: (String) -> Void
    let onFinish: () -> Void

    @FocusState private var isKeyFieldFocused: Bool
    @State private var didCopyLicenseKey = false

    private static let cardScale: CGFloat = 0.9

    private let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    private let appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""

    private var isLicensed: Bool { licenseViewModel.hasVerifiedLicense }

    var body: some View {
        OnboardingStepScreen(
            systemImage: "checkmark.seal.fill",
            title: "",
            subtitle: "",
            contentMaxWidth: 820,
            showsHeader: false
        ) {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    OnboardingTitleText(isLicensed ? "Verification Successful" : OnboardingStage.license.title)

                    Text(
                        isLicensed
                            ? LocalizedStringKey("Your license key is verified. VoiceInk is ready to use on this Mac.")
                            : LocalizedStringKey(OnboardingStage.license.subtitle)
                    )
                    .font(.system(size: 15))
                    .foregroundColor(AppTheme.Text.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560)
                }

                HStack(alignment: .center, spacing: 48) {
                    card
                        .environment(\.proCardScale, Self.cardScale)
                        .background(alignment: .bottom) {
                            ProCardFloor().environment(\.proCardScale, Self.cardScale)
                        }

                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 12) {
                            ProBenefitRow("Lifetime access")
                            ProBenefitRow("Free updates, forever")
                            ProBenefitRow("Priority support")
                        }

                        if !isLicensed {
                            // Same pair as the Pro page: buy in the dark pill, the key beside it.
                            HStack(spacing: 10) {
                                Button(action: onPurchase) {
                                    HStack(spacing: 7) {
                                        Text("Buy VoiceInk Pro")
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 12, weight: .bold))
                                    }
                                }
                                .buttonStyle(ProPillButtonStyle(kind: .primary, height: 42))

                                Button {
                                    isKeyFieldFocused = true
                                } label: {
                                    Label("I have a key", systemImage: "key.fill")
                                }
                                .buttonStyle(ProPillButtonStyle(kind: .secondary, height: 42))
                            }
                            .padding(.top, 24)
                        }

                        if let message = licenseViewModel.validationMessage, !licenseViewModel.validationSuccess {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(AppTheme.Status.error)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: 280, alignment: .leading)
                                .padding(.top, 14)
                        }
                    }
                }
                .padding(.top, 40)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.smooth(duration: 0.5), value: isLicensed)
        } bottomBar: {
            OnboardingBottomBar(
                leadingTitle: isLicensed ? nil : "Back",
                primaryTitle: isLicensed ? "Finish Onboarding" : "Start 7-day Trial",
                isPrimaryEnabled: true,
                onLeading: isLicensed ? nil : onBack,
                onPrimary: isLicensed ? onFinish : onStartTrial
            )
        }
    }

    @ViewBuilder
    private var card: some View {
        if isLicensed {
            ProTitaniumCard(
                maskedKey: maskedLicenseKey,
                devices: devicesText,
                version: "\(appVersion) (\(appBuild))",
                didCopyKey: didCopyLicenseKey,
                sealBounce: 0,
                isTiltEnabled: true,
                revealGrowth: 1,
                onCopyKey: copyLicenseKey
            )
            .transition(.scale(scale: 0.92).combined(with: .opacity))
        } else {
            ProBlankCard(
                licenseKey: $licenseKeyDraft,
                isKeyFocused: $isKeyFieldFocused,
                isHighlighted: licenseViewModel.isValidating,
                statusLabel: "Trial",
                statusValue: trialStatus,
                trialDaysRemaining: trialDaysRemaining,
                isValidating: licenseViewModel.isValidating,
                onActivate: { onActivate(licenseKeyDraft) }
            )
        }
    }

    private var trialStatus: String {
        switch licenseViewModel.licenseState {
        case .trial(let daysRemaining): return String(localized: "\(daysRemaining) days left")
        case .trialExpired: return String(localized: "Ended")
        case .unlicensed: return String(localized: "7 days free")
        case .licensed: return String(localized: "Unavailable")
        }
    }

    private var trialDaysRemaining: Int? {
        if case .trial(let daysRemaining) = licenseViewModel.licenseState {
            return daysRemaining
        }
        return nil
    }

    private var maskedLicenseKey: String {
        let key = licenseViewModel.licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "•••• •••• •••• ••••" }
        return "•••• •••• •••• \(key.suffix(4))"
    }

    private var devicesText: String {
        let limit = licenseViewModel.activationsLimit
        return limit > 0 ? String(localized: "Up to \(limit) Macs") : String(localized: "Unlimited")
    }

    private func copyLicenseKey() {
        let key = licenseViewModel.licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(key, forType: .string)
        CopyFeedback.flash($didCopyLicenseKey, showing: .snappy(duration: 0.22), hiding: .snappy(duration: 0.22))
    }
}
