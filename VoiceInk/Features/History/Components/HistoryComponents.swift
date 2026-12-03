import AppKit
import SwiftUI

enum HistoryLayout {
    static let listTopInset = QuickPanelMetrics.headerHeight + 10
    static let listBottomInset = QuickPanelMetrics.footerHeight + 18
    static let headerInset: CGFloat = 18
    static let actionBarHeight: CGFloat = 44
    static let buttonHeight: CGFloat = 32
}

struct HistorySearchHeader<Accessory: View>: View {
    @Binding var searchText: String
    let searchFocus: FocusState<Bool>.Binding
    var isSearching = false
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 14) {
            TextField("Search transcriptions...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused(searchFocus)
                .frame(maxWidth: 340)

            if isSearching {
                ProgressView()
                    .controlSize(.small)
            }

            accessory()
        }
        .padding(.horizontal, HistoryLayout.headerInset)
        .frame(height: QuickPanelMetrics.headerHeight)
    }
}

struct HistoryEmptyState: View {
    let hasSearchQuery: Bool
    let emptyMessage: LocalizedStringKey

    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: hasSearchQuery ? "magnifyingglass" : "text.bubble")
                .font(.system(size: 28))
                .foregroundStyle(AppTheme.Text.muted)
            Text(hasSearchQuery ? "No matching transcriptions" : "No transcriptions yet")
                .font(.system(size: 14, weight: .medium))
            Text(hasSearchQuery ? "Try another search term." : emptyMessage)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct HistoryFirstRunState: View {
    private static let rows: [(title: CGFloat, preview: CGFloat)] = [(180, 260), (140, 220), (200, 170)]

    var body: some View {
        DictationEmptyState(title: "Your dictation history is collected here") {
            VStack(spacing: 0) {
                ForEach(Array(Self.rows.enumerated()), id: \.offset) { index, row in
                    placeholderRow(title: row.title, preview: row.preview)
                        .overlay(alignment: .top) {
                            if index > 0 {
                                Rectangle()
                                    .fill(HistoryInboxColors.separator)
                                    .frame(height: 1)
                                    .padding(.leading, 58)
                                    .padding(.trailing, 14)
                            }
                        }
                }
            }
            .appGroupedCard()
        }
        .padding(.top, 48)
        .padding(.bottom, 32)
    }

    private func placeholderRow(title: CGFloat, preview: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(AppTheme.Surface.controlActive)
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 8) {
                Capsule()
                    .fill(AppTheme.Surface.controlActive)
                    .frame(width: title, height: 9)
                Capsule()
                    .fill(AppTheme.Surface.card)
                    .frame(width: preview, height: 8)
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            Capsule()
                .fill(AppTheme.Surface.card)
                .frame(width: 34, height: 8)
                .padding(.top, 5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
    }
}

struct HistoryIconButton: View {
    let systemName: String
    let help: LocalizedStringKey
    var isSelected = false
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: systemName)
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .foregroundStyle(AppTheme.Text.secondary)
            .frame(width: 34, height: HistoryLayout.buttonHeight)
            .background(QuickPanelButtonBackground(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct HistoryCommandButton: View {
    let title: LocalizedStringKey
    let systemImage: String?
    let shortcut: String?
    let isDestructive: Bool
    let minimumWidth: CGFloat?
    let action: () -> Void

    init(
        _ title: LocalizedStringKey,
        systemImage: String? = nil,
        shortcut: String? = nil,
        isDestructive: Bool = false,
        minimumWidth: CGFloat? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.isDestructive = isDestructive
        self.minimumWidth = minimumWidth
        self.action = action
    }

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            HStack(spacing: 7) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.Text.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(AppTheme.Surface.controlActive, in: RoundedRectangle(cornerRadius: AppTheme.Radius.small))
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(isDestructive ? AppTheme.Status.error : AppTheme.Text.secondary)
            .padding(.horizontal, 10)
            .frame(minWidth: minimumWidth)
            .frame(height: HistoryLayout.buttonHeight)
            .fixedSize(horizontal: true, vertical: false)
            .background(QuickPanelButtonBackground())
        }
        .buttonStyle(.plain)
    }
}

struct HistoryWindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableAreaView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableAreaView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
