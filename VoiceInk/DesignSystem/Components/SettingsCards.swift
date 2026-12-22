import SwiftUI

enum SettingsLayout {
    /// Same as the Dashboard's column, so page titles line up when switching pages.
    static let maxContentWidth: CGFloat = 1100
    static let pageInset: CGFloat = 24
    /// The title and cards share this column, centred once the window is wider.
    static let pageWidth: CGFloat = maxContentWidth + pageInset * 2
    static let sectionSpacing: CGFloat = 22
    static let rowLeading: CGFloat = 14
    static let rowTrailing: CGFloat = 10
    static let rowVertical: CGFloat = 7
    static let controlHeight: CGFloat = 24
}

// MARK: - Page and section

struct SettingsPage<Content: View>: View {
    private let title: LocalizedStringKey?
    private let content: Content

    init(title: LocalizedStringKey? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                // The header's own 24pt inset matches `pageInset`, so the title lines up with the cards.
                AppScreenHeader(title: title)
                    .frame(maxWidth: SettingsLayout.pageWidth)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
                    content
                }
                .frame(maxWidth: SettingsLayout.maxContentWidth, alignment: .topLeading)
                .padding(.horizontal, SettingsLayout.pageInset)
                .padding(.top, title == nil ? 24 : 6)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .top)
            }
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
                    .font(.body.weight(.semibold))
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
            .font(.body)
            .labeledContentStyle(SettingsLabeledContentStyle())
            .toggleStyle(SettingsToggleStyle())
            .buttonStyle(SettingsButtonStyle())
            .appGroupedCard()

            if let footer {
                Text(footer)
                    .font(.subheadline)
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
    private let section: ((Value) -> String?)?
    private let actions: [SettingsMenuAction]

    init(
        selection: Binding<Value>,
        options: [Value],
        title: @escaping (Value) -> String,
        systemImage: ((Value) -> String)? = nil,
        section: ((Value) -> String?)? = nil,
        actions: [SettingsMenuAction] = []
    ) {
        _selection = selection
        self.options = options
        self.title = title
        self.systemImage = systemImage
        self.section = section
        self.actions = actions
    }

    var body: some View {
        SettingsPopUpButton(
            titles: options.map(title),
            images: systemImage.map { options.map($0) } ?? [],
            sections: section.map { options.map($0) } ?? [],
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
    let sections: [String?]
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

        if coordinator.titles != titles || coordinator.images != images || coordinator.sections != sections
            || coordinator.actionTitles != actionTitles
        {
            coordinator.titles = titles
            coordinator.images = images
            coordinator.sections = sections
            coordinator.actionTitles = actionTitles
            button.removeAllItems()
            // Added through the menu so repeated titles aren't merged. Options are tagged from 1, actions below 0.
            var currentSection: String?
            for (index, title) in titles.enumerated() {
                let section = sections.indices.contains(index) ? sections[index] : nil
                if section != currentSection {
                    currentSection = section
                    if index > 0 {
                        button.menu?.addItem(.separator())
                    }
                    if let section {
                        button.menu?.addItem(.sectionHeader(title: section))
                    }
                }
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.tag = index + 1
                if images.indices.contains(index) {
                    item.image = NSImage(systemSymbolName: images[index], accessibilityDescription: nil)
                }
                button.menu?.addItem(item)
            }
            if !actionTitles.isEmpty {
                button.menu?.addItem(.separator())
                for (index, title) in actionTitles.enumerated() {
                    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                    item.tag = -(index + 1)
                    button.menu?.addItem(item)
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
        var sections: [String?] = []
        var actionTitles: [String] = []
        var optionCount = 0
        var selectedIndex: Int?

        func restoreSelection(in button: NSPopUpButton) {
            if let selectedIndex, selectedIndex < optionCount {
                button.selectItem(withTag: selectedIndex + 1)
            } else {
                button.select(nil)
            }
        }

        @objc func didSelect(_ sender: NSPopUpButton) {
            guard let tag = sender.selectedItem?.tag, tag != 0 else { return }
            if tag > 0 {
                onSelect(tag - 1)
            } else {
                // Actions sit after a separator and never become the selection.
                restoreSelection(in: sender)
                onAction(-tag - 1)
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
    private let section: ((Value) -> String?)?
    private let label: Label

    init(
        selection: Binding<Value>,
        options: [Value],
        title: @escaping (Value) -> String,
        systemImage: ((Value) -> String)? = nil,
        section: ((Value) -> String?)? = nil,
        @ViewBuilder label: () -> Label
    ) {
        _selection = selection
        self.options = options
        self.title = title
        self.systemImage = systemImage
        self.section = section
        self.label = label()
    }

    var body: some View {
        LabeledContent {
            SettingsMenuPicker(
                selection: $selection, options: options, title: title, systemImage: systemImage, section: section)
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
        systemImage: ((Value) -> String)? = nil,
        section: ((Value) -> String?)? = nil
    ) {
        self.init(selection: selection, options: options, title: title, systemImage: systemImage, section: section) {
            Text(titleKey)
        }
    }
}

// MARK: - Styles

struct SettingsLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        SettingsCardRowLayout {
            configuration.label
        } trailing: {
            configuration.content
        }
    }
}

struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        SettingsCardRowLayout {
            configuration.label
        } trailing: {
            SettingsSwitch(isOn: configuration.$isOn)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

private struct SettingsCardRowLayout<Leading: View, Trailing: View>: View {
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

// Settings buttons share the app's glass style.
struct SettingsButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .glassSecondaryButton()
    }
}

struct SettingsSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) { EmptyView() }
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
    }
}
