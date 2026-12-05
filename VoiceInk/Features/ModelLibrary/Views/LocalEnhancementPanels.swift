import AppKit
import SwiftUI

// MARK: - Ollama

struct OllamaDetailPanel: View {
    @EnvironmentObject private var aiService: AIService
    let onClose: () -> Void

    @State private var ollamaBaseURL = UserDefaults.standard.string(forKey: "ollamaBaseURL") ?? "http://localhost:11434"
    @State private var selectedOllamaModel = UserDefaults.standard.string(forKey: "ollamaSelectedModel") ?? "mistral"
    @State private var ollamaUserRefreshError: String?

    private var ollamaModelNames: [String] {
        aiService.availableModels(for: .ollama)
    }

    private var isConnected: Bool {
        aiService.connectedProviders.contains(.ollama)
    }

    var body: some View {
        QuickPanelScaffold {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ProviderConfigurationGroup(title: "Server") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TextField("", text: $ollamaBaseURL, prompt: Text(verbatim: "http://localhost:11434"))
                                    .appTextField()
                                    .disabled(aiService.isOllamaRefreshing)
                                    .onChange(of: ollamaBaseURL) { _, _ in
                                        ollamaUserRefreshError = nil
                                    }

                                Button {
                                    ollamaUserRefreshError = nil
                                    aiService.updateOllamaBaseURL(ollamaBaseURL)
                                    checkOllamaConnectionFromUserAction()
                                } label: {
                                    if aiService.isOllamaRefreshing {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Text(isConnected ? LocalizedStringKey("Refresh") : LocalizedStringKey("Connect"))
                                            .fontWeight(isConnected ? .medium : .semibold)
                                    }
                                }
                                .glassButton(prominent: !isConnected, .regular)
                                .disabled(aiService.isOllamaRefreshing)
                            }

                            ProviderStatusBadge(title: statusTitle, color: isConnected ? AppTheme.Status.positive : .secondary)

                            if let ollamaUserRefreshError {
                                Text(ollamaUserRefreshError)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.Status.error)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if !ollamaModelNames.isEmpty {
                        ProviderConfigurationGroup(title: "Model") {
                            SettingsMenuPicker(
                                selection: $selectedOllamaModel,
                                options: ollamaModelNames,
                                title: { $0 }
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onChange(of: selectedOllamaModel) { _, newValue in
                                aiService.updateSelectedOllamaModel(newValue)
                                aiService.selectModel(newValue, for: .ollama)
                            }
                        }
                    }

                    Text("Use any model served by Ollama on your Mac to enhance transcripts.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 76)
                .padding(.bottom, 20)
            }
        } header: {
            LocalEnhancementPanelHeader(
                title: Text(verbatim: "Ollama"), icon: .asset("provider-ollama"), onClose: onClose)
        }
        .onAppear {
            selectedOllamaModel = aiService.selectedModel(for: .ollama)
        }
    }

    private var statusTitle: LocalizedStringKey {
        if aiService.isOllamaRefreshing { return "Checking" }
        guard isConnected else { return "Disconnected" }
        return ollamaModelNames.isEmpty ? "No models" : "\(ollamaModelNames.count) models"
    }

    private func checkOllamaConnectionFromUserAction() {
        Task { @MainActor in
            let result = await aiService.refreshOllamaAvailability()
            let models = result.models.map(\.name)

            ollamaUserRefreshError = result.errorMessage

            if !models.contains(selectedOllamaModel), let firstModel = models.first {
                selectedOllamaModel = firstModel
                aiService.selectModel(firstModel, for: .ollama)
            }
        }
    }
}

// MARK: - Local CLI

struct LocalCLIDetailPanel: View {
    @EnvironmentObject private var aiService: AIService
    let onClose: () -> Void

    @State private var localCLICommandTemplate = ""
    @State private var localCLITimeoutSeconds = LocalCLIService.defaultTimeoutSeconds
    @State private var isSyncingLocalCLIState = false

    var body: some View {
        QuickPanelScaffold {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ProviderConfigurationGroup(title: "Command") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Start from a template or write your own.")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.Text.secondary)

                                Spacer()

                                Menu {
                                    ForEach(LocalCLITemplate.allCases) { template in
                                        Button(template.displayName) {
                                            aiService.loadLocalCLITemplate(template)
                                            syncLocalCLIStateFromService()
                                        }
                                    }
                                } label: {
                                    Label("Template", systemImage: "doc.on.doc")
                                        .font(.system(size: 12, weight: .medium))
                                }
                                .menuStyle(.button)
                                .glassSecondaryButton()
                                .fixedSize()
                            }

                            TextEditor(text: $localCLICommandTemplate)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 110)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(AppTheme.Surface.textBackground)
                                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                                        .stroke(AppTheme.Border.control.opacity(0.4), lineWidth: 1)
                                )
                                .onChange(of: localCLICommandTemplate) { _, newValue in
                                    guard !isSyncingLocalCLIState else { return }
                                    aiService.updateLocalCLICommandTemplate(newValue)
                                }

                            Text("Variables: VOICEINK_SYSTEM_PROMPT, VOICEINK_USER_PROMPT, VOICEINK_FULL_PROMPT")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(AppTheme.Text.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    ProviderConfigurationGroup(title: "Timeout") {
                        SettingsMenuPicker(
                            selection: $localCLITimeoutSeconds,
                            options: [15.0, 30, 45, 60, 90, 120, 180, 300],
                            title: Self.timeoutTitle
                        )
                        .onChange(of: localCLITimeoutSeconds) { _, newValue in
                            aiService.updateLocalCLITimeoutSeconds(newValue)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 76)
                .padding(.bottom, 20)
            }
        } header: {
            LocalEnhancementPanelHeader(
                title: Text("CLI Provider"),
                icon: .symbol("terminal"),
                infoMessage: "Use an AI command-line tool you already have, such as Claude Code or Codex, to clean up your dictation.",
                infoURL: DocsLink.localCLI,
                onClose: onClose
            )
        }
        .onAppear(perform: syncLocalCLIStateFromService)
    }

    private static func timeoutTitle(_ seconds: Double) -> String {
        switch seconds {
        case 15: String(localized: "15s")
        case 30: String(localized: "30s")
        case 45: String(localized: "45s")
        case 60: String(localized: "60s")
        case 90: String(localized: "90s")
        case 120: String(localized: "120s")
        case 180: String(localized: "180s")
        default: String(localized: "300s")
        }
    }

    private func syncLocalCLIStateFromService() {
        isSyncingLocalCLIState = true
        localCLICommandTemplate = aiService.localCLICommandTemplate
        localCLITimeoutSeconds = aiService.localCLITimeoutSeconds
        DispatchQueue.main.async {
            isSyncingLocalCLIState = false
        }
    }
}

// MARK: - Shared header

private struct LocalEnhancementPanelHeader: View {
    let title: Text
    let icon: CatalogIcon
    var infoMessage: LocalizedStringKey?
    var infoURL: String?
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CatalogIconTile(icon: icon, size: 38)

            HStack(spacing: 4) {
                title
                    .font(.system(size: 15, weight: .semibold))

                if let infoMessage, let infoURL {
                    InfoTip(infoMessage, learnMoreURL: infoURL)
                }
            }

            Spacer()

            GlassCloseButton(action: onClose)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }
}
