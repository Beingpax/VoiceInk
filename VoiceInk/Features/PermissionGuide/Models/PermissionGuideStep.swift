import Foundation

/// The one thing to click next in System Settings.
enum PermissionGuideStep: Equatable {
    // macOS 27.3 and later.
    case clickAddButton
    case pickAppInMenu
    case pickAppInPicker
    case overrideProtections
    case confirmItems
    // After Choose Apps, which isn't enough.
    case leaveChooseApps
    case openAppDetails
    case turnOnFullAccess
    // Every other permission.
    case turnOnApp
    case reopenApp

    case done

    static let count = 3

    /// Which of the three parts of the override this belongs to.
    var number: Int? {
        switch self {
        case .clickAddButton, .pickAppInMenu, .pickAppInPicker: return 1
        case .overrideProtections, .leaveChooseApps, .openAppDetails, .turnOnFullAccess: return 2
        case .confirmItems: return 3
        case .turnOnApp, .reopenApp, .done: return nil
        }
    }
}
