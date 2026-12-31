import AVFoundation
import AppKit

/// A Privacy & Security pane where people allow something VoiceInk needs.
enum PrivacySettingsPane {
    case microphone
    case accessibility
    case screenRecording

    var isAllowed: Bool {
        switch self {
        case .microphone:
            return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .accessibility:
            return ControlPermission.isGranted
        case .screenRecording:
            return CGPreflightScreenCaptureAccess()
        }
    }

    func open() {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    private var urlString: String {
        switch self {
        case .microphone:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .accessibility:
            // Also opens Device Control and Data Access, and System & App Protection Override.
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .screenRecording:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        }
    }
}
