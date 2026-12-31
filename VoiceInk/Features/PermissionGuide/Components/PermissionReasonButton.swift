import SwiftUI

/// An info button that explains why VoiceInk asks for a permission.
struct PermissionReasonButton: View {
    let pane: PrivacySettingsPane
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.body.weight(.medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Why is this needed?")
        .accessibilityLabel("Why is this needed?")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Why is this needed?")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                PermissionReasonDetails(reason: PermissionReason(for: pane))
            }
            .padding(16)
            .frame(width: 300, alignment: .leading)
        }
    }
}
