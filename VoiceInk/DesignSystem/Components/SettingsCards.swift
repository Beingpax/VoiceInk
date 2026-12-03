import SwiftUI

enum SettingsLayout {
    static let maxContentWidth: CGFloat = 860
    static let pageInset: CGFloat = 28
    static let sectionSpacing: CGFloat = 22
    static let rowLeading: CGFloat = 14
    static let rowTrailing: CGFloat = 10
    static let rowVertical: CGFloat = 7
    static let controlHeight: CGFloat = 24
    static let controlRadius: CGFloat = AppTheme.Radius.small
}

// MARK: - Page and section

struct SettingsPage<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
                content
            }
            .frame(maxWidth: SettingsLayout.maxContentWidth, alignment: .topLeading)
            .padding(.horizontal, SettingsLayout.pageInset)
            .padding(.top, 24)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

struct SettingsPanelContent<Content: View>: View {
    private let topInset: CGFloat
    private let bottomInset: CGFloat
    private let content: Content

    init(topInset: CGFloat = 14, bottomInset: CGFloat = 24, @ViewBuilder content: () -> Content) {
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}

/// A titled card of settings rows; each child view becomes a row with an inset divider above it.
struct SettingsSection<Header: View, Accessory: View, Content: View>: View {
    private let header: Header
    private let accessory: Accessory
    private let footer: LocalizedStringKey?
    private let content: Content

    init(
        footer: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.header = header()
        self.accessory = accessory()
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                header
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                Spacer(minLength: 8)
                accessory
                    .buttonStyle(SettingsButtonStyle())
                    .controlSize(.small)
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 22)

            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                            .frame(maxWidth: .infinity, minHeight: SettingsLayout.controlHeight, alignment: .leading)
                            .padding(.leading, SettingsLayout.rowLeading)
                            .padding(.trailing, SettingsLayout.rowTrailing)
                            .padding(.vertical, SettingsLayout.rowVertical)
                            // Each row owns its divider so insertions don't shift lines.
                            .overlay(alignment: .top) {
                                if row.id != rows.first?.id {
                                    Divider()
                                        .opacity(0.55)
                                        .padding(.leading, SettingsLayout.rowLeading)
                                }
                            }
                            .transition(.opacity)
                    }
                }
            }
            .font(.system(size: 13))
            .labeledContentStyle(SettingsLabeledContentStyle())
            .toggleStyle(SettingsToggleStyle())
            .buttonStyle(SettingsButtonStyle())
            .appGroupedCard()

            if let footer {
                Text(footer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

extension SettingsSection where Header == Text, Accessory == EmptyView {
    init(_ title: LocalizedStringKey, footer: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.init(footer: footer, content: content, header: { Text(title) }, accessory: { EmptyView() })
    }
}

extension SettingsSection where Header == Text {
    init(
        _ title: LocalizedStringKey,
        footer: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(footer: footer, content: content, header: { Text(title) }, accessory: accessory)
    }
}

extension SettingsSection where Accessory == EmptyView {
    init(
        footer: LocalizedStringKey? = nil,
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header
    ) {
        self.init(footer: footer, content: content, header: header, accessory: { EmptyView() })
    }
}

// MARK: - Menu picker

/// A command listed below a menu picker's options, such as "New Prompt…".
struct SettingsMenuAction {
    let title: String
    let action: () -> Void
}

/// The system pop-up button, sized to the selected option rather than the longest one.
struct SettingsMenuPicker<Value: Hashable>: View {
    @Binding private var selection: Value
    private let options: [Value]
    private let title: (Value) -> String
    private let systemImage: ((Value) -> String)?
    private let actions: [SettingsMenuAction]

    init(
        selection: Binding<Value>,
        options: [Value],
        title: @escaping (Value) -> String,
        systemImage: ((Value) -> String)? = nil,
        actions: [SettingsMenuAction] = []
    ) {
        _selection = selection
        self.options = options
        self.title = title
        self.systemImage = systemImage
        self.actions = actions
    }

    var body: some View {
        SettingsPopUpButton(
            titles: options.map(title),
            images: systemImage.map { options.map($0) } ?? [],
            actionTitles: actions.map(\.title),
            selectedIndex: options.firstIndex(of: selection),
            onSelect: { index in
                guard options.indices.contains(index) else { return }
                selection = options[index]
            },
            onAction: { index in
                guard actions.indices.contains(index) else { return }
                actions[index].action()
            }
        )
    }
}

private struct SettingsPopUpButton: NSViewRepresentable {
    let titles: [String]
    let images: [String]
    let actionTitles: [String]
    let selectedIndex: Int?
    let onSelect: (Int) -> Void
    let onAction: (Int) -> Void

    private static let maxWidth: CGFloat = 280

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> FittingPopUpButton {
        let button = FittingPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.didSelect(_:))
        button.lineBreakMode = .byTruncatingMiddle
        return button
    }

    func updateNSView(_ button: FittingPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        coordinator.onAction = onAction
        coordinator.optionCount = titles.count

        if coordinator.titles != titles || coordinator.images != images || coordinator.actionTitles != actionTitles {
            coordinator.titles = titles
            coordinator.images = images
            coordinator.actionTitles = actionTitles
            button.removeAllItems()
            // Added through the menu so repeated titles aren't merged.
            for (index, title) in titles.enumerated() {
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                if images.indices.contains(index) {
                    item.image = NSImage(systemSymbolName: images[index], accessibilityDescription: nil)
                }
                button.menu?.addItem(item)
            }
            if !actionTitles.isEmpty {
                button.menu?.addItem(.separator())
                for title in actionTitles {
                    button.menu?.addItem(NSMenuItem(title: title, action: nil, keyEquivalent: ""))
                }
            }
        }

        coordinator.selectedIndex = selectedIndex
        coordinator.restoreSelection(in: button)

        button.isEnabled = context.environment.isEnabled
        button.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FittingPopUpButton, context: Context) -> CGSize? {
        let size = nsView.intrinsicContentSize
        return CGSize(width: min(size.width, Self.maxWidth), height: size.height)
    }

    final class Coordinator: NSObject {
        var onSelect: (Int) -> Void = { _ in }
        var onAction: (Int) -> Void = { _ in }
        var titles: [String] = []
        var images: [String] = []
        var actionTitles: [String] = []
        var optionCount = 0
        var selectedIndex: Int?

        func restoreSelection(in button: NSPopUpButton) {
            if let selectedIndex, selectedIndex < optionCount {
                button.selectItem(at: selectedIndex)
            } else {
                button.select(nil)
            }
        }

        @objc func didSelect(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard index >= 0 else { return }
            if index < optionCount {
                onSelect(index)
            } else {
                // Actions sit after a separator and never become the selection.
                restoreSelection(in: sender)
                onAction(index - optionCount - 1)
            }
        }
    }
}

private final class FittingPopUpButton: NSPopUpButton {
    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        guard let font, let selected = titleOfSelectedItem else { return size }

        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let widest = itemTitles.map { ($0 as NSString).size(withAttributes: attributes).width }.max() ?? 0
        let current = (selected as NSString).size(withAttributes: attributes).width
        return NSSize(width: ceil(size.width - (widest - current)), height: size.height)
    }
}

struct SettingsPicker<Value: Hashable, Label: View>: View {
    @Binding private var selection: Value
    private let options: [Value]
    private let title: (Value) -> String
    private let systemImage: ((Value) -> String)?
    private let label: Label

    init(
        selection: Binding<Value>,
        options: [Value],
        title: @escaping (Value) -> String,
        systemImage: ((Value) -> String)? = nil,
        @ViewBuilder label: () -> Label
    ) {
        _selection = selection
        self.options = options
        self.title = title
        self.systemImage = systemImage
        self.label = label()
    }

    var body: some View {
        LabeledContent {
            SettingsMenuPicker(selection: $selection, options: options, title: title, systemImage: systemImage)
        } label: {
            label
        }
    }
}

extension SettingsPicker where Label == Text {
    init(
        _ titleKey: LocalizedStringKey,
        selection: Binding<Value>,
        options: [Value],
        title: @escaping (Value) -> String,
        systemImage: ((Value) -> String)? = nil
    ) {
        self.init(selection: selection, options: options, title: title, systemImage: systemImage) { Text(titleKey) }
    }
}

// MARK: - Styles

struct SettingsLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        SettingsRowLayout {
            configuration.label
        } trailing: {
            configuration.content
        }
    }
}

struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SettingsRowLayout {
            configuration.label
        } trailing: {
            SettingsSwitch(isOn: configuration.$isOn)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

private struct SettingsRowLayout<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 12) {
            leading
                .opacity(isEnabled ? 1 : 0.45)
            Spacer(minLength: 12)
            trailing
        }
    }
}

struct SettingsButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SettingsButtonBody(configuration: configuration)
    }
}

private struct SettingsButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(AppTheme.Text.primary)
            .padding(.horizontal, 10)
            .frame(minHeight: SettingsLayout.controlHeight)
            .background(
                RoundedRectangle(cornerRadius: SettingsLayout.controlRadius, style: .continuous)
                    .fill(AppTheme.Text.primary.opacity(fillOpacity))
            )
            .contentShape(RoundedRectangle(cornerRadius: SettingsLayout.controlRadius, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    private var fillOpacity: Double {
        guard isEnabled else { return 0.05 }
        if configuration.isPressed { return 0.13 }
        return isHovered ? 0.10 : 0.06
    }
}

struct SettingsSwitch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    private let width: CGFloat = 32
    private let height: CGFloat = 19
    private let inset: CGFloat = 2

    var body: some View {
        let knob = height - inset * 2

        Capsule(style: .continuous)
            .fill(isOn ? AppTheme.Accent.primary : AppTheme.Surface.controlActive)
            .frame(width: width, height: height)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(AppTheme.Surface.switchKnob)
                    .shadow(color: AppTheme.Shadow.lifted, radius: 1.5, y: 1)
                    .frame(width: knob, height: knob)
                    .padding(inset)
            }
            .contentShape(Capsule())
            .onTapGesture {
                guard isEnabled else { return }
                isOn.toggle()
            }
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isOn)
    }
}
