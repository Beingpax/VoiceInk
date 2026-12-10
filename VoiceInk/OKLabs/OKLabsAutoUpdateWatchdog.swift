#if OKLABS
import Foundation
import os

enum OKLabsAutoUpdateWatchdog {
    private static let queue = DispatchQueue(label: "uk.oklabs.voiceink-autoupdate.watchdog", qos: .utility)
    private static let logger = Logger(subsystem: "uk.oklabs.voiceink-autoupdate", category: "watchdog")

    static func start() -> DispatchSourceTimer? {
        let bundle = Bundle.main
        let installedApp = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/VoiceInk.app")
        guard bundle.bundleURL.resolvingSymlinksInPath().path == installedApp.resolvingSymlinksInPath().path,
              let script = bundle.url(forResource: "launch-agent", withExtension: "sh") else { return nil }

        // Only release bundles may refresh the durable scripts. Local builds can
        // still repair the LaunchAgent using their bundled watchdog.
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let releaseRun = version?.contains("+oklabs.") == true &&
            bundle.object(forInfoDictionaryKey: "OKLabsSourceRevision") == nil
            ? build?.split(separator: ".").last.flatMap { Int($0) } : nil

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path, "--watchdog", releaseRun.map { String($0) } ?? ""]
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    logger.error("Watchdog exited with status \(process.terminationStatus)")
                }
            } catch {
                logger.error("Could not run updater watchdog: \(error.localizedDescription, privacy: .public)")
            }
        }
        timer.schedule(deadline: .now(), repeating: .seconds(3600), leeway: .seconds(60))
        timer.resume()
        return timer
    }
}
#endif
