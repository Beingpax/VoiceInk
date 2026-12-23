import SwiftUI

struct LocalModelDetailPanel: View {
    enum Subject {
        case transcription(any TranscriptionModel)
        case refine(VoiceInkRefineModel)
    }

    let subject: Subject
    let controller: LocalModelController
    let onDelete: () -> Void
    let onClose: () -> Void

    private var state: LocalModelInstallState {
        switch subject {
        case .transcription(let model): return controller.state(for: model)
        case .refine(let model): return controller.refineState(for: model)
        }
    }

    private var specs: LocalModelSpecs {
        switch subject {
        case .transcription(let model): return controller.specs(for: model)
        case .refine(let model): return .refine(model)
        }
    }

    private var family: LocalModelFamily {
        switch subject {
        case .transcription(let model): return LocalModelFamily(model: model)
        case .refine: return .refine
        }
    }

    private var title: String {
        switch subject {
        case .transcription(let model): return model.displayName
        case .refine(let model): return model.displayName
        }
    }

    private var summary: String {
        switch subject {
        case .transcription(let model): return model.description
        case .refine(.mini):
            return String(
                localized:
                    "Removes fillers and false starts, applies your spoken corrections, and formats lists, emails, and numbers. Everything stays on your Mac."
            )
        case .refine(.v1):
            return String(
                localized:
                    "The VoiceInk Refine model. It's larger and slower, but better than Refine Mini."
            )
        }
    }

    var body: some View {
        QuickPanelScaffold {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    summaryStrip

                    Text(verbatim: summary)
                        .font(.callout)
                        .foregroundStyle(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    detailsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 76)
                .padding(.bottom, 20)
            }
        } header: {
            header
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            CatalogIconTile(icon: family.icon, size: 38)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    if isRecommended {
                        RecommendedModelSeal(size: 13)
                    }
                }
                Text(verbatim: family.publisher)
                    .font(.caption)
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(1)
            }

            Spacer()

            GlassCloseButton(action: onClose)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }

    // MARK: - Summary

    private var summaryStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                summaryLeading
                    .frame(maxWidth: .infinity, alignment: .leading)
                summaryActions
            }

            if state == .downloaded, let bundle = metalUpgrade {
                Divider()
                metalUpgradeRow(bundle)
            }

            if state == .downloaded, let service = refineService, service.canUpgrade {
                Divider()
                refineUpgradeRow(service)
            }

            // Only a failed VoiceInk Refine download needs a line of its own.
            if let error = refineErrorNote {
                Divider()
                Text(error)
                    .font(.caption)
                    .foregroundStyle(AppTheme.Status.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppCardBackground())
    }

    @ViewBuilder
    private var summaryLeading: some View {
        switch state {
        case .notDownloaded:
            summaryText(specs.sizeText ?? "—", detail: String(localized: "Download size"))
        case .downloading(let progress, let isIndeterminate):
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: isIndeterminate ? String(localized: "Preparing…") : downloadedAmount(progress))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                Group {
                    if isIndeterminate {
                        ProgressView()
                    } else {
                        ProgressView(value: progress)
                    }
                }
                .progressViewStyle(.linear)
                .tint(AppTheme.Text.primary)
                .frame(maxWidth: 220)
            }
        case .optimizing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                summaryText(
                    String(localized: "Optimizing for this Mac"),
                    detail: String(localized: "This only happens the first time."))
            }
        case .downloaded:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.Text.primary)
                summaryText(
                    String(localized: "Downloaded"),
                    detail: specs.sizeText.map { String(format: String(localized: "%@ on this Mac"), $0) })
            }
        case .builtIn:
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.Text.primary)
                summaryText(String(localized: "Built into macOS"), detail: String(localized: "Nothing to download"))
            }
        case .unavailable(let reason):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.Status.warningStrong)
                summaryText(String(localized: "Not available on this Mac"), detail: reason)
            }
        }
    }

    @ViewBuilder
    private var summaryActions: some View {
        switch state {
        case .notDownloaded:
            CatalogDownloadButton(
                style: .regular,
                title: refineService?.downloadError != nil ? "Retry" : "Download",
                action: download
            )
        case .downloading:
            CatalogGhostButton(title: "Cancel", action: cancelDownload)
        case .downloaded:
            HStack(spacing: 6) {
                CatalogGhostButton(title: "Finder", systemImage: "folder", action: showInFinder)
                    .help("Show in Finder")
                CatalogGhostButton(title: "Delete", systemImage: "trash", isDestructive: true, action: onDelete)
                    .help("Delete Model")
            }
        case .optimizing, .builtIn, .unavailable:
            EmptyView()
        }
    }

    private var metalUpgrade: CohereMetalBundle? {
        transcribeCppModel.flatMap { controller.transcribeCppModelManager.metalUpgrade(for: $0) }
    }

    private func metalUpgradeRow(_ bundle: CohereMetalBundle) -> some View {
        upgradeRow(
            title: String(localized: "Faster engine available"),
            detail: String(
                format: String(
                    localized: "Quicker results and smoother live text. %@ download."
                ),
                ByteCountFormatter.string(fromByteCount: bundle.totalSize, countStyle: .file)
            )
        ) {
            if let model = transcribeCppModel {
                controller.transcribeCppModelManager.startMetalUpgrade(model)
            }
        }
    }

    private func refineUpgradeRow(_ service: VoiceInkRefineService) -> some View {
        let size = ByteCountFormatter.string(fromByteCount: service.model.totalBytes, countStyle: .file)
        return upgradeRow(
            title: String(localized: "Newer version available"),
            detail: "\(service.model.upgradeBenefit) · \(size)"
        ) {
            service.startDownload()
        }
    }

    private func upgradeRow(title: String, detail: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "bolt.fill")
                    .font(.callout)
                    .foregroundStyle(AppTheme.Text.primary)
                summaryText(title, detail: detail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CatalogDownloadButton(style: .regular, title: "Upgrade", action: action)
        }
    }

    private var refineErrorNote: String? {
        guard state == .notDownloaded || refineService?.canUpgrade == true else { return nil }
        return refineService?.downloadError
    }

    private func summaryText(_ title: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
            if let detail {
                Text(verbatim: detail)
                    .font(.caption)
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func downloadedAmount(_ progress: Double) -> String {
        guard let megabytes = specs.sizeInMB, let total = specs.sizeText else {
            return progress.formatted(.percent.precision(.fractionLength(0)))
        }
        let done = ByteCountFormatter.string(fromByteCount: Int64(progress * megabytes * 1_000_000), countStyle: .file)
        return String(format: String(localized: "%@ of %@"), done, total)
    }

    // MARK: - Sections

    private var detailsSection: some View {
        ProviderModelListSection(title: "Details") {
            switch subject {
            case .transcription(let model):
                infoRow("Languages", systemImage: "globe", value: model.catalogLanguageLabel)
                Divider()
                infoRow(
                    "Real-time streaming", systemImage: "waveform",
                    value: model.supportsStreaming ? String(localized: "Yes") : String(localized: "No"))
            case .refine(let model):
                infoRow("Purpose", systemImage: "sparkles", value: String(localized: "Enhancement"))
                Divider()
                infoRow("Languages", systemImage: "globe", value: Self.languageList(model.languageCodes))
            }
            Divider()
            infoRow("Runs on", systemImage: "lock.shield", value: String(localized: "This Mac, privately"))
            if let ram = specs.ramInGB {
                Divider()
                infoRow("Memory", systemImage: "memorychip", value: String(format: "%.1f GB", ram))
            }
            Divider()
            if let model = transcribeCppModel, controller.transcribeCppModelManager.hasEngineChoice(model) {
                enginePickerRow(model)
            } else {
                infoRow("Engine", systemImage: "cpu", value: family.engineName)
            }
            if let size = specs.sizeText {
                Divider()
                infoRow("Size", systemImage: "internaldrive", value: size)
            }
        }
    }

    private func infoRow(_ title: LocalizedStringKey, systemImage: String, value: String) -> some View {
        HStack(spacing: 10) {
            detailIcon(systemImage, size: 24)

            Text(title)
                .font(.callout.weight(.medium))

            Spacer()

            Text(verbatim: value)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 8)
    }

    private func enginePickerRow(_ model: TranscribeCppModel) -> some View {
        let manager = controller.transcribeCppModelManager
        return HStack(spacing: 10) {
            detailIcon("cpu", size: 24)

            Text("Engine")
                .font(.callout.weight(.medium))

            InfoTip(engineTip(for: model))
                .padding(.leading, -6)

            Spacer()

            Picker("Engine", selection: Binding(
                get: { manager.selectedEngine(for: model) },
                set: { manager.selectEngine($0, for: model) }
            )) {
                ForEach(CohereEngine.allCases) { engine in
                    Text(verbatim: engineTitle(engine)).tag(engine)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            .disabled(manager.hasActiveTask(model))
        }
        .padding(.vertical, 6)
    }

    private func engineTip(for model: TranscribeCppModel) -> LocalizedStringKey {
        guard let speed = CohereMetalModelCatalog.measuredSpeed(for: model.name) else {
            return "cohere-metal runs on your Mac's GPU and is recommended on Apple Silicon for faster transcription."
        }
        return "cohere-metal runs on your Mac's GPU and is recommended on Apple Silicon for faster transcription. On an M2 Pro, \(model.displayName) transcribes \(speed.gpu)× faster than real time with cohere-metal, and \(speed.standard)× with transcribe.cpp."
    }

    private func engineTitle(_ engine: CohereEngine) -> String {
        switch engine {
        case .gpu: String(localized: "cohere-metal (GPU)")
        case .standard: family.engineName
        }
    }

    private func detailIcon(_ systemName: String, size: CGFloat) -> some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.26)
                    .fill(AppTheme.Surface.control)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.26)
                            .stroke(AppTheme.Border.control.opacity(0.45), lineWidth: 1)
                    )
            )
    }

    // MARK: - Helpers

    private var isRecommended: Bool {
        switch subject {
        case .transcription(let model): return RecommendedLocalModels.sealed.contains(model.name)
        case .refine(let model): return model.isRecommended
        }
    }

    private var transcribeCppModel: TranscribeCppModel? {
        if case .transcription(let model) = subject { return model as? TranscribeCppModel }
        return nil
    }

    private var refineModel: VoiceInkRefineModel? {
        if case .refine(let model) = subject { return model }
        return nil
    }

    private var refineService: VoiceInkRefineService? {
        refineModel.map(VoiceInkRefineService.service(for:))
    }

    private static func languageList(_ codes: [String]) -> String {
        // Name the languages in the app's own language, which can differ from the system's.
        let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        let names = codes.compactMap { locale.localizedString(forLanguageCode: $0) }
        let shown = Array(names.prefix(3)).formatted(.list(type: .and, width: .narrow).locale(locale))
        let remaining = names.count - 3
        return remaining > 0 ? "\(shown) \(String(localized: "+ \(remaining) more"))" : shown
    }

    private func download() {
        switch subject {
        case .transcription(let model): controller.download(model)
        case .refine: refineService?.startDownload()
        }
    }

    private func cancelDownload() {
        switch subject {
        case .transcription(let model): controller.cancelDownload(model)
        case .refine: refineService?.cancelDownload()
        }
    }

    private func showInFinder() {
        switch subject {
        case .transcription(let model): controller.showInFinder(model)
        case .refine(let model): controller.showRefineInFinder(model)
        }
    }
}
