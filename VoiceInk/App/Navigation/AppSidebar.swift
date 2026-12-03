import AppKit
import SwiftUI

enum SidebarLayout {
    static let width: CGFloat = 220
    static let horizontalInset: CGFloat = 10
    /// Clears the traffic lights, which sit over the sidebar in a hidden-title-bar window.
    static let topInset: CGFloat = 40
    static let rowSpacing: CGFloat = 3
    static let bottomInset: CGFloat = 14
    static let rowHeight: CGFloat = 38
    static let rowRadius: CGFloat = AppTheme.Radius.medium
    static let trailingRadius: CGFloat = AppTheme.Radius.large
}

struct AppSidebar: View {
    @Binding var selectedView: ViewType
    @Binding var searchText: String
    let searchFocusRequest: Int
    let isSearching: Bool
    let onSearchSubmit: () -> Void
    let onSearchMove: (Int) -> Void

    @FocusState private var isNavigationFocused: Bool
    @State private var typeSelectBuffer = ""
    @State private var lastTypeSelectDate = Date.distantPast

    private static let typeSelectTimeout: TimeInterval = 1

    var body: some View {
        VStack(spacing: 0) {
            SidebarSearchField(
                text: $searchText,
                focusRequest: searchFocusRequest,
                onSubmit: onSearchSubmit,
                onMove: onSearchMove
            )
            .padding(.horizontal, SidebarLayout.horizontalInset)
            .padding(.top, SidebarLayout.topInset)
            .padding(.bottom, 12)

            navigation
        }
        .frame(width: SidebarLayout.width)
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
        .overlay(alignment: .top) {
            titleBarStrip
        }
        .ignoresSafeArea(.container, edges: .top)
        .onAppear {
            ViewType.assertSidebarItemsCoverAllCases()
        }
    }

    private var navigation: some View {
        VStack(spacing: 0) {
            rows(ViewType.primaryItems)

            Spacer(minLength: 16)

            rows(ViewType.secondaryItems)
                .padding(.bottom, SidebarLayout.bottomInset)
        }
        .focusable()
        .focused($isNavigationFocused)
        .focusEffectDisabled()
        .onKeyPress(.downArrow) {
            moveSelection(by: 1)
        }
        .onKeyPress(.upArrow) {
            moveSelection(by: -1)
        }
        .onKeyPress(characters: .alphanumerics, phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            return typeSelect(press.characters)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Sidebar"))
    }

    private var titleBarStrip: some View {
        Color.clear
            .frame(height: SidebarLayout.topInset)
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents(true)
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    Self.performTitleBarDoubleClick()
                }
            )
            .accessibilityHidden(true)
    }

    private func rows(_ items: [ViewType]) -> some View {
        VStack(spacing: SidebarLayout.rowSpacing) {
            ForEach(items) { viewType in
                SidebarRow(
                    viewType: viewType,
                    isSelected: !isSearching && selectedView == viewType
                ) {
                    select(viewType)
                    isNavigationFocused = true
                }
            }
        }
        .padding(.horizontal, SidebarLayout.horizontalInset)
    }

    private func select(_ viewType: ViewType) {
        searchText = ""
        selectedView = viewType
    }

    private func moveSelection(by offset: Int) -> KeyPress.Result {
        let items = ViewType.sidebarOrder
        guard let current = items.firstIndex(of: selectedView) else { return .ignored }
        let target = min(max(current + offset, 0), items.count - 1)
        if target != current || isSearching {
            select(items[target])
        }
        return .handled
    }

    private func typeSelect(_ characters: String) -> KeyPress.Result {
        let now = Date()
        if now.timeIntervalSince(lastTypeSelectDate) > Self.typeSelectTimeout {
            typeSelectBuffer = ""
        }
        lastTypeSelectDate = now
        typeSelectBuffer += characters.lowercased()

        let prefix = typeSelectBuffer
        guard let match = ViewType.sidebarOrder.first(where: {
            $0.displayName.lowercased().hasPrefix(prefix)
        }) else {
            return .handled
        }
        select(match)
        return .handled
    }

    /// Follows "Double-click a window's title bar to" in System Settings › Desktop & Dock.
    private static func performTitleBarDoubleClick() {
        guard let window = NSApp.keyWindow else { return }
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize":
            window.performMiniaturize(nil)
        case "None":
            break
        default:
            window.performZoom(nil)
        }
    }
}

// MARK: - Background

private struct SidebarBackground: View {
    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            bottomTrailingRadius: SidebarLayout.trailingRadius,
            topTrailingRadius: SidebarLayout.trailingRadius,
            style: .continuous
        )
    }

    var body: some View {
        VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            .clipShape(shape)
            .overlay {
                // The divider follows the trailing edge and its corners only, so no line
                // appears along the window's own edges.
                // Twice as wide and clipped to the shape: 1 pt drawn inside the edge.
                shape
                    .stroke(AppTheme.Border.control.opacity(0.55), lineWidth: 2)
                    .clipShape(shape)
                    .mask(alignment: .trailing) {
                        Rectangle()
                            .frame(width: SidebarLayout.trailingRadius + 2)
                    }
            }
            .ignoresSafeArea(.container, edges: .top)
    }
}

// MARK: - Items

extension ViewType {
    var title: LocalizedStringKey {
        switch self {
        case .transcribeAudio:
            return "Transcribe"
        default:
            return LocalizedStringKey(rawValue)
        }
    }

    static let primaryItems: [ViewType] = [
        .dashboard,
        .modes,
        .transcribeAudio,
        .history,
        .dictionary,
        .models,
        .audio,
    ]

    static let secondaryItems: [ViewType] = [
        .settings,
        .license,
    ]

    static var sidebarOrder: [ViewType] {
        primaryItems + secondaryItems
    }

    var displayName: String {
        switch self {
        case .transcribeAudio:
            return NSLocalizedString("Transcribe", comment: "Sidebar item")
        default:
            return NSLocalizedString(rawValue, comment: "Sidebar item")
        }
    }

    static func assertSidebarItemsCoverAllCases() {
        #if DEBUG
            let sidebarItems = primaryItems + secondaryItems
            assert(Set(sidebarItems) == Set(allCases) && sidebarItems.count == allCases.count)
        #endif
    }

    var sidebarTint: Color {
        switch self {
        case .dashboard: return AppTheme.Sidebar.dashboard
        case .modes: return AppTheme.Sidebar.modes
        case .models: return AppTheme.Sidebar.models
        case .audio: return AppTheme.Sidebar.fallback
        case .dictionary: return AppTheme.Sidebar.dictionary
        case .history: return AppTheme.Sidebar.audio
        case .transcribeAudio: return AppTheme.Sidebar.transcribeAudio
        case .settings: return AppTheme.Sidebar.fallback
        case .license: return AppTheme.Sidebar.license
        }
    }

    /// Each section's symbol, reused elsewhere so a feature keeps one icon.
    var icon: String {
        switch self {
        case .dashboard: return "gauge.medium"
        case .transcribeAudio: return "waveform.path"
        case .history: return "doc.text.fill"
        case .models: return "cpu"
        case .modes: return "sparkles.square.fill.on.square"
        case .audio: return "mic.fill"
        case .dictionary: return "text.book.closed.fill"
        case .settings: return "gearshape.fill"
        case .license: return "checkmark.seal.fill"
        }
    }
}

private struct SidebarRow: View {
    let viewType: ViewType
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: SidebarLayout.rowRadius, style: .continuous)
    }

    private var selectedForegroundColor: Color {
        AppTheme.Text.onAccent
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                SidebarIconTile(systemName: viewType.icon, background: viewType.sidebarTint)
                    .accessibilityHidden(true)

                Text(viewType.title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? selectedForegroundColor : AppTheme.Text.primary)
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: SidebarLayout.rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape
                    .fill(isSelected ? AppTheme.Dashboard.blue : .clear)
                    .overlay {
                        shape.strokeBorder(
                            isSelected ? selectedForegroundColor.opacity(0.18) : .clear,
                            lineWidth: 1
                        )
                    }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help(viewType.title)
        .accessibilityLabel(viewType.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: isSelected)
    }
}

struct SidebarIconTile: View {
    let systemName: String
    let background: Color
    var size: CGFloat = 24

    var body: some View {
        let scale = size / 24
        ZStack {
            RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                .fill(background)
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .fill(AppTheme.OnDark.fillStrong)
                        .frame(height: 11 * scale)
                        .blendMode(.screen)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .strokeBorder(AppTheme.OnDark.fillStrong, lineWidth: 0.5 * max(1, scale * 0.8))
                }
                .shadow(color: AppTheme.Shadow.soft, radius: 1.2 * scale, y: scale)

            Image(systemName: systemName)
                .font(.system(size: 14.5 * scale, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(AppTheme.OnDark.text)
                .shadow(color: AppTheme.Shadow.soft, radius: 0.5 * scale, y: 0.5 * scale)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Search field

private struct SidebarSearchField: View {
    @Binding var text: String
    let focusRequest: Int
    let onSubmit: () -> Void
    let onMove: (Int) -> Void

    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 34

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: SidebarLayout.rowRadius, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isFocused ? AppTheme.Text.primary : AppTheme.Text.secondary)
                .accessibilityHidden(true)

            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .focused($isFocused)
                .onSubmit(onSubmit)
                .onKeyPress(.downArrow) {
                    onMove(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    onMove(-1)
                    return .handled
                }
                .onKeyPress(.escape) {
                    text = ""
                    isFocused = false
                    return .handled
                }
                .accessibilityLabel(Text("Search settings"))

            trailingAccessory
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .background {
            shape.fill(fillColor)
        }
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: 1)
        }
        .overlay {
            if isFocused {
                RoundedRectangle(cornerRadius: SidebarLayout.rowRadius + 2.5, style: .continuous)
                    .stroke(AppTheme.Accent.border, lineWidth: 3)
                    .padding(-2.5)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(shape)
        .onTapGesture {
            isFocused = true
        }
        .onHover { isHovered = $0 }
        .onChange(of: focusRequest) { _, _ in
            isFocused = true
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isFocused)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: text.isEmpty)
    }

    @ViewBuilder
    private var trailingAccessory: some View {
        if !text.isEmpty {
            Button {
                text = ""
                isFocused = true
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Clear")
            .accessibilityLabel(Text("Clear search"))
            .transition(.opacity)
        } else if !isFocused {
            Text(verbatim: "⌘F")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .frame(height: 18)
                .background(
                    AppTheme.Surface.subtle,
                    in: RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                )
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    private var fillColor: Color {
        if isFocused {
            return AppTheme.Surface.control
        }
        return isHovered ? AppTheme.Surface.card : AppTheme.Surface.subtle
    }

    private var borderColor: Color {
        isFocused ? AppTheme.Accent.foreground : AppTheme.Surface.subtle
    }
}
