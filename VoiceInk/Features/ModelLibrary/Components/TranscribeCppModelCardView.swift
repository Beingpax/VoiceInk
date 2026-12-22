import SwiftUI

struct TranscribeCppModelCardView: View {
    let model: TranscribeCppModel
    let isDownloaded: Bool
    @ObservedObject private var modelManager = TranscribeCppModelManager.shared

    private var isDownloading: Bool { modelManager.isModelDownloading(model) }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color(.labelColor))

                    Spacer()
                }

                HStack(spacing: 12) {
                    Label(model.language, appSymbol: "globe")
                    Label(sizeText, appSymbol: "internaldrive")
                    HStack(spacing: 3) {
                        Text("Speed")
                        progressDotsWithNumber(value: model.speed * 10)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    HStack(spacing: 3) {
                        Text("Accuracy")
                        progressDotsWithNumber(value: model.accuracy * 10)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .font(.system(size: 11))
                .foregroundColor(Color(.secondaryLabelColor))
                .lineLimit(1)

                Text(model.description)
                    .font(.system(size: 11))
                    .foregroundColor(Color(.secondaryLabelColor))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)

                engineSection
                progressSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            actionSection
        }
        .padding(16)
        .background(AppMaterialCardBackground())
    }

    private var sizeText: String {
        guard let bundle = modelManager.displayedGPUBundle(for: model) else { return model.size }
        return ByteCountFormatter.string(fromByteCount: bundle.totalSize, countStyle: .file)
    }

    @ViewBuilder
    private var engineSection: some View {
        if modelManager.hasEngineChoice(model) {
            HStack(spacing: 6) {
                Text("Engine")
                InfoTip(engineTip)
                Picker("Engine", selection: Binding(
                    get: { modelManager.selectedEngine(for: model) },
                    set: { modelManager.selectEngine($0, for: model) }
                )) {
                    Text("cohere-metal (GPU)").tag(CohereEngine.gpu)
                    Text(verbatim: "transcribe.cpp").tag(CohereEngine.standard)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                .disabled(modelManager.hasActiveTask(model))
            }
            .font(.system(size: 11))
            .foregroundColor(Color(.secondaryLabelColor))
            .padding(.top, 4)

            if isDownloaded, let bundle = modelManager.metalUpgrade(for: model) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(
                        String(
                            format: String(localized: "Quicker results and smoother live text. %@ download."),
                            ByteCountFormatter.string(fromByteCount: bundle.totalSize, countStyle: .file)
                        )
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    Button("Upgrade") { modelManager.startMetalUpgrade(model) }
                        .controlSize(.small)
                        .help("A faster engine for this model runs on your Mac's GPU")
                }
                .font(.system(size: 11))
                .foregroundColor(Color(.secondaryLabelColor))
            }
        }
    }

    private var engineTip: LocalizedStringKey {
        guard let speed = CohereMetalModelCatalog.measuredSpeed(for: model.name) else {
            return "cohere-metal runs on your Mac's GPU and is recommended on Apple Silicon for faster transcription."
        }
        return "cohere-metal runs on your Mac's GPU and is recommended on Apple Silicon for faster transcription. On an M2 Pro, \(model.displayName) transcribes \(speed.gpu)× faster than real time with cohere-metal, and \(speed.standard)× with transcribe.cpp."
    }

    @ViewBuilder
    private var progressSection: some View {
        if let status = modelManager.downloadStatus(for: model) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(status.message)
                        .lineLimit(1)

                    if status.isIndeterminate {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.65)
                    }

                    Spacer()

                    Text(status.fractionCompleted, format: .percent.precision(.fractionLength(0)))
                        .fontDesign(.monospaced)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color(.secondaryLabelColor))

                ProgressView(value: status.fractionCompleted)
                    .progressViewStyle(.linear)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }
    }

    private var actionSection: some View {
        HStack(spacing: 8) {
            if isDownloaded && !isDownloading {
                modelStatusPill("Downloaded", systemImage: "checkmark.circle")

                Menu {
                    Button(role: .destructive) {
                        modelManager.deleteModel(model)
                    } label: {
                        Label("Delete Model", appSymbol: "trash")
                    }

                    Button {
                        modelManager.showModelInFinder(model)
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
                    if isDownloading {
                        modelManager.cancelDownload(model)
                    } else {
                        modelManager.startDownload(model)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(LocalizedStringKey(isDownloading ? "Cancel" : "Download"))
                        Image(appSymbol: isDownloading ? "xmark.circle" : "arrow.down.circle")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule().fill(isDownloading ? AppTheme.Action.destructiveFill : AppTheme.Accent.primary)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
