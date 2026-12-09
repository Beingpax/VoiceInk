import AppKit
import SwiftUI

struct VoiceInkRefineModelCardView: View {
    @ObservedObject var service: VoiceInkRefineService
    let deleteAction: () -> Void

    private var model: VoiceInkRefineModel { service.model }

    private var summary: String {
        switch model {
        case .mini:
            return String(
                localized:
                    "Removes fillers and false starts, applies your spoken corrections, and formats lists, emails, and numbers. Everything stays on your Mac."
            )
        case .v1:
            return String(
                localized:
                    "The original Refine model. It cleans up English dictation, but it's larger and slower than Refine Mini."
            )
        }
    }

    private static func languageList(_ codes: [String]) -> String {
        // Name the languages in the app's own language, which can differ from the system's.
        let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let names = codes.compactMap { locale.localizedString(forLanguageCode: $0) }
        let shown = Array(names.prefix(3)).formatted(.list(type: .and, width: .narrow).locale(locale))
        let remaining = names.count - 3
        return remaining > 0 ? "\(shown) \(String(localized: "+ \(remaining) more"))" : shown
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                headerSection
                metadataSection
                descriptionSection
                progressSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            actionSection
        }
        .padding(16)
        .background(AppMaterialCardBackground())
    }

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(model.displayName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color(.labelColor))

            if model.isRecommended {
                Text("Recommended")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(red: 0.96, green: 0.79, blue: 0.63)))
            }

            Spacer()
        }
    }

    private var metadataSection: some View {
        HStack(spacing: 12) {
            Label("Enhancement Model", appSymbol: "sparkles")
            Label("On-Device", appSymbol: "checkmark.shield")
            Label {
                Text(verbatim: Self.languageList(model.languageCodes))
            } icon: {
                Image(appSymbol: "globe")
            }
            Label {
                Text(verbatim: ByteCountFormatter.string(fromByteCount: model.totalBytes, countStyle: .file))
            } icon: {
                Image(appSymbol: "internaldrive")
            }
            Label {
                Text(verbatim: String(format: "%.1f GB", model.peakMemoryGB))
            } icon: {
                Image(appSymbol: "cpu")
            }
        }
        .font(.system(size: 11))
        .foregroundColor(Color(.secondaryLabelColor))
        .lineLimit(1)
    }

    private var descriptionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary)
                .font(.system(size: 11))
                .foregroundColor(Color(.secondaryLabelColor))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            if !model.isRecommended {
                Text("Use VoiceInk Refine Mini instead. It's twice as fast and uses half the memory.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.Status.warningStrong)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let unavailableDescription = service.unavailableDescription {
                Text(unavailableDescription)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.Status.warningStrong)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var progressSection: some View {
        if service.isDownloading {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(downloadDetail)
                        .lineLimit(1)

                    Spacer()

                    Text(
                        service.downloadProgress,
                        format: .percent.precision(.fractionLength(0))
                    )
                    .fontDesign(.monospaced)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color(.secondaryLabelColor))

                ProgressView(value: service.downloadProgress)
                    .progressViewStyle(.linear)
                    .accessibilityLabel("Model download progress")
                    .accessibilityValue(Text(verbatim: downloadAccessibilityValue))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }

        if let downloadError = service.downloadError {
            Text(downloadError)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppTheme.Status.error)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    private var actionSection: some View {
        HStack(spacing: 8) {
            switch service.availability {
            case .unsupportedIntel, .insufficientMemory:
                modelStatusPill("Unavailable", systemImage: "exclamationmark.triangle")
            case .available:
                if service.isDownloading {
                    Button {
                        service.cancelDownload()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Cancel")
                            Image(appSymbol: "xmark.circle")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppTheme.Action.destructiveFill))
                    }
                    .buttonStyle(.plain)
                } else if service.isDownloaded {
                    modelStatusPill("Downloaded", systemImage: "checkmark.circle")

                    Menu {
                        Button(role: .destructive, action: deleteAction) {
                            Label("Delete Model", appSymbol: "trash")
                        }

                        Button {
                            if let modelURL = service.downloadedModelURL {
                                NSWorkspace.shared.selectFile(
                                    modelURL.path,
                                    inFileViewerRootedAtPath: ""
                                )
                            }
                        } label: {
                            Label("Show in Finder", appSymbol: "folder")
                        }
                    } label: {
                        Image(appSymbol: "ellipsis.circle")
                            .font(.system(size: 14))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 20, height: 20)
                } else {
                    Button {
                        service.startDownload()
                    } label: {
                        HStack(spacing: 4) {
                            if service.downloadError == nil {
                                Text("Download")
                            } else {
                                Text("Retry")
                            }
                            Image(appSymbol: "arrow.down.circle")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(AppTheme.Accent.primary)
                                .shadow(color: AppTheme.Accent.shadow, radius: 2, x: 0, y: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var downloadDetail: String {
        if service.isFinalizingDownload {
            return String(localized: "Finalizing model files…")
        }

        let downloaded = ByteCountFormatter.string(
            fromByteCount: service.downloadedBytes,
            countStyle: .file
        )
        let total = ByteCountFormatter.string(
            fromByteCount: service.totalDownloadBytes,
            countStyle: .file
        )

        return String(
            format: String(localized: "%@ of %@"),
            downloaded,
            total
        )
    }

    private var downloadAccessibilityValue: String {
        let percentage = service.downloadProgress.formatted(
            .percent.precision(.fractionLength(0))
        )
        return "\(percentage). \(downloadDetail)"
    }
}
