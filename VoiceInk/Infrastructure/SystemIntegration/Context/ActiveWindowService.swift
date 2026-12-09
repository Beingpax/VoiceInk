import AppKit
import Foundation
import os

@MainActor
class ActiveWindowService: ObservableObject {
    struct Application {
        let bundleIdentifier: String
        var runningApplication: NSRunningApplication?
    }

    private struct URLRules: Equatable {
        let modeID: UUID
        let urls: [String]
    }

    static let shared = ActiveWindowService()
    @Published var currentApplication: NSRunningApplication?

    private let frontmostApplication: () -> Application?
    private let configurations: () -> [ModeConfig]
    private let apply: (ModeConfig) -> Void
    private let currentURL: (BrowserType) async throws -> String
    private var selectionID = UUID()

    private let logger = Logger(
        subsystem: "com.prakashjoshipax.voiceink",
        category: "browser.detection"
    )

    init(
        frontmostApplication: @escaping () -> Application? = {
            guard let app = NSWorkspace.shared.frontmostApplication,
                let bundleIdentifier = app.bundleIdentifier
            else { return nil }
            return Application(bundleIdentifier: bundleIdentifier, runningApplication: app)
        },
        configurations: @escaping () -> [ModeConfig] = { ModeManager.shared.configurations },
        apply: @escaping (ModeConfig) -> Void = { ModeManager.shared.setActiveConfiguration($0) },
        currentURL: @escaping (BrowserType) async throws -> String = {
            try await BrowserURLService.shared.getCurrentURL(from: $0)
        }
    ) {
        self.frontmostApplication = frontmostApplication
        self.configurations = configurations
        self.apply = apply
        self.currentURL = currentURL
    }

    /// Applies the recording's mode and returns it to the recording; nil means no decision.
    /// A later request never cancels an earlier lookup, but only the newest one updates the global mode.
    /// Diagnostics carry identifiers and decisions only, never URLs, titles or mode names.
    @discardableResult
    func beginApplyingConfiguration(
        modeId: UUID? = nil,
        shouldApply: @escaping @MainActor () -> Bool = { true }
    ) -> Task<UUID?, Never> {
        let diagnosticID = UUID().uuidString
        guard shouldApply() else {
            logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=skipped-inactive-request")
            return Task { nil }
        }
        selectionID = UUID()
        let selectionID = selectionID
        let configurations = configurations()

        if let modeId, let config = configurations.first(where: { $0.id == modeId }) {
            apply(config)
            logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=explicit-mode mode=\(config.id.uuidString, privacy: .public)")
            return Task { config.id }
        }
        if let modeId {
            logger.notice("Mode detection id=\(diagnosticID, privacy: .public) requestedMode=\(modeId.uuidString, privacy: .public) result=missing-explicit-mode continuing=automatic-detection")
        }

        guard let application = frontmostApplication() else {
            logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=no-frontmost-app-or-bundle-id")
            return Task { nil }
        }
        currentApplication = application.runningApplication
        let bundleIdentifier = application.bundleIdentifier
        let enabledConfigurations = configurations.filter(\.isEnabled)
        let appConfig = enabledConfigurations.first {
            $0.allAppConfigs.contains { $0.bundleIdentifier == bundleIdentifier }
        }
        let quickConfig = appConfig ?? enabledConfigurations.first(where: \.isDefault)
        if let quickConfig { apply(quickConfig) }
        let fallbackID = quickConfig?.id
        let source = appConfig != nil ? "app-rule" : (quickConfig != nil ? "default-mode" : "existing-effective-mode")
        logger.notice(
            "Mode detection id=\(diagnosticID, privacy: .public) app=\(bundleIdentifier, privacy: .public) stage=fallback source=\(source, privacy: .public) mode=\(fallbackID?.uuidString ?? "none", privacy: .public)"
        )

        let rules = Self.urlRules(in: configurations)
        guard let browser = BrowserType.allCases.first(where: { $0.bundleIdentifier == bundleIdentifier }) else {
            logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=website-check-skipped reason=app-not-a-supported-browser")
            return Task { fallbackID }
        }
        guard !rules.isEmpty else {
            logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=website-check-skipped reason=no-website-rules")
            return Task { fallbackID }
        }
        logger.notice("Mode detection id=\(diagnosticID, privacy: .public) stage=reading-browser-url browser=\(browser.displayName, privacy: .public)")

        return Task { [weak self] in
            guard let self else { return fallbackID }
            do {
                try Task.checkCancellation()
                let url = try await self.currentURL(browser)
                try Task.checkCancellation()
                // Recorder focus changes do not replace the recording's original application.
                guard shouldApply(),
                    application.runningApplication?.isTerminated != true,
                    Self.urlRules(in: self.configurations()) == rules
                else {
                    self.logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=discarded-browser-result reason=inactive-request")
                    return fallbackID
                }
                guard let config = self.configuration(for: url, rules: rules) else {
                    self.logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=no-website-match retainedMode=\(fallbackID?.uuidString ?? "none", privacy: .public)")
                    return fallbackID
                }
                if self.selectionID == selectionID { self.apply(config) }
                self.logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=website-match mode=\(config.id.uuidString, privacy: .public)")
                return config.id
            } catch is CancellationError {
                self.logger.notice("Mode detection id=\(diagnosticID, privacy: .public) result=cancelled-browser-read")
                return fallbackID
            } catch {
                let reason = (error as? BrowserURLError).map { String(describing: $0) } ?? "unexpected-error"
                self.logger.error(
                    "Mode detection id=\(diagnosticID, privacy: .public) result=browser-url-failed browser=\(browser.displayName, privacy: .public) reason=\(reason, privacy: .public) fallback-retained=true")
                return fallbackID
            }
        }
    }

    func applyConfiguration(modeId: UUID? = nil) async {
        _ = await beginApplyingConfiguration(modeId: modeId).value
    }

    private static func urlRules(in configurations: [ModeConfig]) -> [URLRules] {
        configurations.filter(\.isEnabled).compactMap {
            let urls = $0.allURLConfigs.map { ModeManager.normalizedURL($0.url) }.filter { !$0.isEmpty }
            return urls.isEmpty ? nil : URLRules(modeID: $0.id, urls: urls)
        }
    }

    /// Triggers match the tab's host or a subdomain, with any trigger path anchored on a segment boundary.
    private func configuration(for url: String, rules: [URLRules]) -> ModeConfig? {
        guard let target = ModeManager.target(ofBrowserURL: url) else { return nil }
        guard let rule = rules.first(where: {
            $0.urls.contains { ModeManager.trigger($0, matches: target) }
        }) else { return nil }
        return configurations().first { $0.id == rule.modeID && $0.isEnabled }
    }
}
