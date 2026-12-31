import AppKit

/// A window System Settings has on screen. Reading its size and position needs no permission.
struct SystemSettingsWindow: Equatable {
    enum Kind {
        /// The main window or one of its sheets.
        case window
        /// The system's app picker.
        case picker
        /// An open menu, such as the one under the + button.
        case menu
    }

    let id: CGWindowID
    var frame: CGRect
    var kind = Kind.window

    private static let bundleIdentifier = "com.apple.systempreferences"
    // Leaves out tooltips and other small helper windows.
    private static let minimumSize = CGSize(width: 200, height: 100)

    static var isAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
    }

    static var isAppInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleIdentifier
    }

    /// Front to back while System Settings is the active app, so the main window comes last.
    @MainActor
    static func visibleWindows() -> [SystemSettingsWindow] {
        guard isAppInFront,
            let settings = NSWorkspace.shared.frontmostApplication?.processIdentifier,
            let primaryTop = NSScreen.screens.first?.frame.maxY,
            let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return [] }

        return rows.compactMap { row in
            guard let layer = row[kCGWindowLayer as String] as? Int, let kind = windowKind(atLayer: layer),
                let owner = row[kCGWindowOwnerPID as String] as? pid_t,
                owner == settings || (kind == .menu && isPrivacyPaneProcess(owner)),
                let id = row[kCGWindowNumber as String] as? CGWindowID,
                let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                kind == .menu || (rect.width >= minimumSize.width && rect.height >= minimumSize.height)
            else { return nil }
            // The window list measures down from the top of the main screen; AppKit measures up.
            let frame = CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
            return SystemSettingsWindow(id: id, frame: frame, kind: kind)
        }
    }

    private static func windowKind(atLayer layer: Int) -> Kind? {
        switch layer {
        case NSWindow.Level.normal.rawValue: return .window
        case NSWindow.Level.modalPanel.rawValue: return .picker
        case NSWindow.Level.popUpMenu.rawValue: return .menu
        default: return nil
        }
    }

    /// Privacy & Security runs in its own process. Other apps also keep windows at the menu level.
    private static func isPrivacyPaneProcess(_ processID: pid_t) -> Bool {
        var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN))
        let length = proc_pidpath(processID, &path, UInt32(path.count))
        guard length > 0 else { return false }
        return String(decoding: path.prefix(Int(length)), as: UTF8.self)
            .hasPrefix(SystemSettingsLabel.privacyPanePath)
    }
}
