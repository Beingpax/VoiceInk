import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct AudioTranscribeView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var engine: VoiceInkEngine
    @ObservedObject private var modeManager = ModeManager.shared
    @StateObject private var transcriptionManager = AudioTranscriptionManager.shared
    @State private var isDropTargeted = false
    @State private var showModePopover = false
    @State private var expandedItemId: UUID?

    private var selectedMode: ModeConfig? {
        modeManager.currentEffectiveConfiguration
    }

    private var completedCount: Int {
        transcriptionManager.queue.filter { $0.status == .completed }.count
    }

    private var failedCount: Int {
        transcriptionManager.queue.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            AppScreenHeader(title: "Transcribe Audio") {
                if !transcriptionManager.queue.isEmpty {
                    headerControls
                }
            }

            if transcriptionManager.queue.isEmpty {
                emptyStateView
            } else {
                queueView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDrop(of: [.fileURL, .data, .audio, .movie], isTargeted: $isDropTargeted) { providers in
            handleDroppedFiles(providers)
            return true
        }
        .overlay {
            if isDropTargeted && !transcriptionManager.queue.isEmpty {
                dropOverlay
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openFileForTranscription)) { notification in
            if let url = notification.userInfo?["url"] as? URL {
                transcriptionManager.addToQueue(urls: [url])
            }
        }
        .onChange(of: transcriptionManager.lastCompletedItemId) { _, newId in
            if let newId {
                withAnimation(.easeInOut(duration: 0.3)) {
                    expandedItemId = newId
                }
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 0) {
            Spacer()

            ZStack {
                AppGroupedCardBackground()
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.Radius.xlarge, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [8]))
                            .foregroundColor(isDropTargeted ? AppTheme.Accent.primary : AppTheme.Border.control)
                    )
                    .animation(.easeInOut(duration: 0.15), value: isDropTargeted)

                VStack(spacing: 14) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 32))
                        .foregroundColor(isDropTargeted ? AppTheme.Accent.primary : AppTheme.Text.muted)

                    Text("Drop audio or video files here")
                        .font(.headline)

                    Text("or")
                        .foregroundColor(AppTheme.Text.secondary)

                    Button("Choose Files") {
                        selectFiles()
                    }
                    .glassSecondaryButton(.regular)
                }
                .padding(32)
            }
            .frame(maxWidth: 480, maxHeight: 200)

            Text("Supports WAV, MP3, M4A, AIFF, MP4, MOV, AAC, FLAC, CAF, AMR, OGG, OPUS, 3GP")
                .font(.caption)
                .foregroundColor(AppTheme.Text.secondary)
                .padding(.top, 12)

            Spacer()
        }
        .padding()
    }

    // MARK: - Queue

    private var queueView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                queueSectionHeader

                VStack(spacing: 0) {
                    ForEach(Array(transcriptionManager.queue.enumerated()), id: \.element.id) { index, item in
                        AudioFileRow(
                            item: item,
                            isExpanded: expandedItemId == item.id,
                            onToggleExpand: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    expandedItemId = expandedItemId == item.id ? nil : item.id
                                }
                            },
                            onRemove: {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    transcriptionManager.removeFromQueue(id: item.id)
                                    if expandedItemId == item.id { expandedItemId = nil }
                                }
                            },
                            onRetry: {
                                transcriptionManager.retryItem(id: item.id)
                                startProcessing()
                            }
                        )
                        .padding(.horizontal, ModelCatalogLayout.rowInset)
                        .padding(.vertical, 10)
                        .frame(minHeight: 46)
                        // Each row owns its divider so removals don't shift lines.
                        .overlay(alignment: .top) {
                            if index > 0 {
                                Divider()
                                    .opacity(0.6)
                                    .padding(.leading, ModelCatalogLayout.rowInset)
                            }
                        }
                    }
                }
                .appGroupedCard()

                Text("Drop files anywhere to add more")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
            }
            .padding(.horizontal, ModelCatalogLayout.horizontalInset)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
    }

    private var queueSectionHeader: some View {
        HStack(spacing: 7) {
            Text("Files")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.secondary)

            Text(verbatim: "\(transcriptionManager.queue.count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.muted)

            if completedCount > 0 {
                Text(String(localized: "· \(completedCount) done"))
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Text.muted)
            }

            if failedCount > 0 {
                Text(String(localized: "· \(failedCount) failed"))
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Status.error)
            }

            Spacer(minLength: 8)

            Button {
                selectFiles()
            } label: {
                Label("Add Files", systemImage: "plus")
            }
            .glassSecondaryButton()
            .help("Add files")

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    transcriptionManager.clearAll()
                    expandedItemId = nil
                }
            } label: {
                Label("Clear", systemImage: "xmark.bin")
            }
            .glassSecondaryButton()
            .help("Clear all items")
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 24)
    }

    // MARK: - Header Controls

    private var headerControls: some View {
        HStack(spacing: 8) {
            modePicker

            if transcriptionManager.isProcessingQueue {
                Button {
                    transcriptionManager.cancelProcessing()
                } label: {
                    Label("Cancel", systemImage: "stop.fill")
                        .foregroundStyle(AppTheme.Status.error)
                }
                .glassSecondaryButton(.regular)
                .help("Cancel transcription")
            } else if transcriptionManager.hasPendingItems {
                Button {
                    startProcessing()
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .fontWeight(.semibold)
                }
                .glassPrimaryButton(.regular)
                .disabled(selectedMode == nil)
                .help(selectedMode == nil ? Text("Select an enabled mode to start") : Text("Start transcription"))
            }
        }
    }

    @ViewBuilder
    private var modePicker: some View {
        if modeManager.enabledConfigurations.isEmpty {
            Text("No mode")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(AppTheme.Text.secondary)
                .fixedSize()
        } else if let selectedMode {
            Button {
                showModePopover.toggle()
            } label: {
                HStack(spacing: 6) {
                    ModeIconView(icon: selectedMode.icon, size: selectedMode.icon.kind == .emoji ? 13 : 11)
                        .frame(width: 16)
                    Text(selectedMode.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(AppTheme.Text.secondary)
                }
            }
            .glassSecondaryButton(.regular)
            .help("Mode used for these files")
            .popover(isPresented: $showModePopover, arrowEdge: .bottom) {
                ModePopover(selectedModeId: selectedMode.id) { mode in
                    selectMode(mode)
                }
            }
        }
    }

    private func selectMode(_ mode: ModeConfig) {
        modeManager.setActiveConfiguration(mode)
        showModePopover = false
    }

    private func startProcessing() {
        guard let selectedMode else { return }
        transcriptionManager.startProcessing(modelContext: modelContext, engine: engine, mode: selectedMode)
    }

    // MARK: - Drop Overlay

    private var dropOverlay: some View {
        RoundedRectangle(cornerRadius: AppTheme.Radius.xlarge, style: .continuous)
            .strokeBorder(AppTheme.Accent.primary, style: StrokeStyle(lineWidth: 1.5, dash: [8]))
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.xlarge, style: .continuous)
                    .fill(AppTheme.Accent.fill)
            )
            .overlay {
                Text("Drop to add files")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(AppTheme.Accent.primary)
            }
            .padding(16)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
    }

    // MARK: - File Handling

    private func selectFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio, .movie]

        if panel.runModal() == .OK {
            transcriptionManager.addToQueue(urls: panel.urls)
        }
    }

    private func handleDroppedFiles(_ providers: [NSItemProvider]) {
        let typeIdentifiers = [
            UTType.fileURL.identifier,
            UTType.audio.identifier,
            UTType.movie.identifier,
            UTType.data.identifier,
            "public.file-url",
        ]

        for provider in providers {
            for typeIdentifier in typeIdentifiers {
                if provider.hasItemConformingToTypeIdentifier(typeIdentifier) {
                    provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, error in
                        if let error = error {
                            print("Error loading dropped file: \(error)")
                            return
                        }

                        var fileURL: URL?

                        if let url = item as? URL {
                            fileURL = url
                        } else if let data = item as? Data {
                            if let url = URL(dataRepresentation: data, relativeTo: nil) {
                                fileURL = url
                            } else if let urlString = String(data: data, encoding: .utf8),
                                let url = URL(string: urlString)
                            {
                                fileURL = url
                            }
                        } else if let urlString = item as? String {
                            fileURL = URL(string: urlString)
                        }

                        if let finalURL = fileURL {
                            DispatchQueue.main.async {
                                self.transcriptionManager.addToQueue(urls: [finalURL])
                            }
                        }
                    }
                    break
                }
            }
        }
    }
}
