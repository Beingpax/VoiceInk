import SwiftUI

/// The reasons themselves, shown in the guide card and behind the info button.
struct PermissionReasonDetails: View {
    let reason: PermissionReason

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(reason.uses, id: \.self) { use in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.Text.secondary)
                            .accessibilityHidden(true)
                        Text(verbatim: use)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.callout)
                }
            }

            if let groupingNote = reason.groupingNote {
                Text(verbatim: groupingNote)
                    .font(.callout.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach([reason.optionalNote, reason.cloudNote].compactMap { $0 }, id: \.self) { note in
                Text(verbatim: note)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(AppTheme.Text.primary)
    }
}

#Preview("Full access") {
    PermissionReasonDetails(reason: PermissionReason(for: .accessibility))
        .padding(16)
        .frame(width: 300, alignment: .leading)
}
