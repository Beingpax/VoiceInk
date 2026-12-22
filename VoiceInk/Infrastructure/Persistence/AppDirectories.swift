import Foundation

enum AppDirectories {
    private static let applicationSupport =
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support", isDirectory: true)

    // Model downloads, shared by every build.
    static let downloads = applicationSupport.appendingPathComponent("com.prakashjoshipax.VoiceInk", isDirectory: true)

    // Per-build persistence directory: Debug and LOCAL_BUILD stay isolated from the installed app.
    static var data: URL { VoiceInkPersistence.directoryURL }

    static var recordings: URL { data.appendingPathComponent("Recordings", isDirectory: true) }
}
