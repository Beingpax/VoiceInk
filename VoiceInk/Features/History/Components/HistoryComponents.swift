import AppKit
import SwiftUI

enum HistoryLayout {
    static let listTopInset = QuickPanelMetrics.headerHeight + 10
    static let listBottomInset = QuickPanelMetrics.footerHeight + 18
    static let headerInset: CGFloat = 18
    static let actionBarHeight: CGFloat = 44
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
