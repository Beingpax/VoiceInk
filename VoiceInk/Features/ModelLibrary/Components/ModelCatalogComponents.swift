import AppKit
import SwiftUI

enum ModelCatalogLayout {
    static let horizontalInset: CGFloat = 24
    static let columnSpacing: CGFloat = 12
    static let sizeColumn: CGFloat = 72
    static let statusColumn: CGFloat = 118
    static let rowInset: CGFloat = 12
    static let rowHeight: CGFloat = 54
    static let tileSize: CGFloat = 30
}

// MARK: - Surfaces

enum CatalogSurface {
    /// Row groups sit clearly above the window background in both appearances.
    static let card = dynamic(light: NSColor(white: 1, alpha: 0.94), dark: NSColor(white: 1, alpha: 0.075))
    static let cardBorder = dynamic(light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.09))
    static let cardShadow = dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 0, alpha: 0))

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

struct CatalogCardBackground: View {
    var cornerRadius: CGFloat = AppTheme.Radius.card

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(CatalogSurface.card)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(CatalogSurface.cardBorder, lineWidth: 1)
            )
            .shadow(color: CatalogSurface.cardShadow, radius: 2, y: 1)
    }
}

// MARK: - Icons

/// A brand logo, symbol or the app icon, styled like provider logos.
struct CatalogIconTile: View {
    let icon: CatalogIcon
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: max(7, size * 0.25), style: .continuous)

        Group {
            switch icon {
            case .asset(let name):
                Image(name)
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .padding(size * 0.22)
                    .frame(width: size, height: size)
                    .background(shape.fill(Color.white.opacity(0.92)))
                    .overlay(shape.stroke(AppTheme.Border.control.opacity(0.45), lineWidth: 1))
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary.opacity(0.8))
                    .frame(width: size, height: size)
                    .background(shape.fill(AppTheme.Surface.control))
                    .overlay(shape.stroke(AppTheme.Border.control.opacity(0.35), lineWidth: 1))
            case .appIcon:
                // The app icon carries its own shape and margin.
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size * 1.18, height: size * 1.18)
                    .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Row

enum ModelCatalogRowLeading {
    case icon(CatalogIcon)
    case provider(ProviderDescriptor)
}

struct ModelCatalogRow<Status: View>: View {
    let leading: ModelCatalogRowLeading
    let title: String
    let subtitle: String
    /// Download size for on-device models; empty for everything else.
    var size: String?
    let isSelected: Bool
    let onOpen: () -> Void
    @ViewBuilder let status: () -> Status

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: ModelCatalogLayout.columnSpacing) {
            HStack(spacing: 11) {
                ModelCatalogLeadingTile(leading: leading, size: ModelCatalogLayout.tileSize)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.primary)
                        .lineLimit(1)

                    Text(verbatim: subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: size ?? "")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.secondary)
                .lineLimit(1)
                .frame(width: ModelCatalogLayout.sizeColumn, alignment: .leading)

            status()
                .frame(width: ModelCatalogLayout.statusColumn, alignment: .trailing)
        }
        .padding(.horizontal, ModelCatalogLayout.rowInset)
        .frame(minHeight: ModelCatalogLayout.rowHeight)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAction(named: Text("Show Details"), onOpen)
    }

    private var rowBackground: Color {
        if isSelected { return AppTheme.Accent.fillSubtle }
        return isHovered ? AppTheme.Insights.hover : .clear
    }
}

struct ModelCatalogLeadingTile: View {
    let leading: ModelCatalogRowLeading
    let size: CGFloat

    var body: some View {
        switch leading {
        case .icon(let icon):
            CatalogIconTile(icon: icon, size: size)
        case .provider(let descriptor):
            ProviderBrandIcon(
                descriptor: descriptor,
                fallbackSystemImage: descriptor.hasTranscription ? "captions.bubble.fill" : "sparkles",
                isSelected: false,
                size: size,
                iconSize: size * 0.5
            )
        }
    }
}

// MARK: - Status

// MARK: - Button styles

// Liquid Glass on macOS 26 and later, bordered styles before that.
extension View {
    /// The main action in a view.
    @ViewBuilder
    func catalogPrimaryButton(_ size: ControlSize = .small) -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        } else {
            buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        }
    }

    /// Every other action.
    @ViewBuilder
    func catalogSecondaryButton(_ size: ControlSize = .small) -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        } else {
            buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(size)
        }
    }

    /// Primary until the job is done, then secondary (Connect becomes Refresh, for example).
    @ViewBuilder
    func catalogButton(prominent: Bool, _ size: ControlSize = .small) -> some View {
        if prominent {
            catalogPrimaryButton(size)
        } else {
            catalogSecondaryButton(size)
        }
    }
}

/// Closes a catalog side panel: a glass circle on macOS 26 and later.
struct CatalogCloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(macOS 26.0, *) {
            Button(action: action) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel(Text("Close"))
        } else {
            AppIconButton(
                systemName: "xmark",
                help: "Close",
                size: 28,
                iconSize: 14,
                cornerRadius: AppTheme.Radius.control,
                action: action
            )
        }
    }
}

/// Merges neighbouring glass buttons into one shape on macOS 26.
struct CatalogGlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// A small determinate ring in the accent color.
struct CatalogProgressRing: View {
    let progress: Double
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.02), 1))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: progress)
        }
        .frame(width: size, height: size)
    }
}

/// Solid accent capsule: the system's prominent button style.
struct CatalogDownloadButton: View {
    enum Style {
        /// For list rows.
        case compact
        /// Slightly larger, for the detail panel.
        case regular
    }

    var style: Style = .compact
    var title: LocalizedStringKey = "Download"
    let action: () -> Void

    var body: some View {
        // Text only, like the App Store's Get button.
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
        }
        .catalogPrimaryButton(style == .compact ? .small : .regular)
        .fixedSize()
    }
}

/// Download progress; click to cancel.
struct CatalogDownloadingStatus: View {
    let progress: Double
    let isIndeterminate: Bool
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            if isIndeterminate {
                ProgressView()
                    .controlSize(.small)
            } else {
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Button(action: onCancel) {
                ZStack {
                    if !isIndeterminate {
                        CatalogProgressRing(progress: progress, size: 20)
                    }
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                }
                .frame(width: 20, height: 20)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Cancel download")
            .accessibilityLabel(Text("Cancel download"))
        }
    }
}

/// A gray checkmark for a finished state, labeled for tooltips and VoiceOver.
struct CatalogDoneMark: View {
    let label: LocalizedStringKey

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(height: 22)
            .help(Text(label))
            .accessibilityLabel(Text(label))
    }
}

/// Row actions such as Connect and Set Up.
struct CatalogRowButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
        }
        .catalogPrimaryButton()
        .fixedSize()
    }
}

/// Secondary actions in panels: the bordered capsule.
struct CatalogGhostButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage)
            } else {
                Text(title)
            }
        }
        .catalogSecondaryButton(.regular)
        .foregroundStyle(isDestructive ? AppTheme.Status.error : AppTheme.Text.primary)
        .fixedSize()
    }
}

// MARK: - Header controls

struct CatalogScopePill: View {
    let title: LocalizedStringKey
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(verbatim: "\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .opacity(isSelected ? 0.75 : 1)
                    .foregroundStyle(isSelected ? AnyShapeStyle(AppTheme.Text.onAccent) : AnyShapeStyle(AppTheme.Text.muted))
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(AppTheme.Text.onAccent) : AnyShapeStyle(AppTheme.Text.secondary))
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Capsule().fill(isSelected ? AppTheme.Accent.primary : Color.clear))
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : AppTheme.Border.control, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeInOut(duration: 0.12), value: isSelected)
    }
}

/// Adds a custom model.
struct CatalogAddButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
                .fontWeight(.semibold)
        }
        .catalogPrimaryButton()
        .fixedSize()
    }
}

/// A search button that widens to the left into a search field.
struct CatalogExpandableSearch: View {
    @Binding var text: String

    @State private var isExpanded = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let expandedWidth: CGFloat = 200
    private let height: CGFloat = 28

    var body: some View {
        HStack(spacing: 6) {
            if isExpanded {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.Text.muted)

                TextField("Search models", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($isFocused)
                    .onExitCommand(perform: collapse)

                Button(action: collapse) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.muted)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel(Text("Clear search"))
            } else {
                Button(action: expand) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .frame(width: height, height: height)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Search models")
                .accessibilityLabel(Text("Search models"))
            }
        }
        .padding(.horizontal, isExpanded ? 10 : 0)
        .frame(width: isExpanded ? expandedWidth : height, height: height, alignment: .leading)
        .background(Capsule().fill(AppTheme.Surface.subtle))
        .clipShape(Capsule())
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: isExpanded)
        .onChange(of: isFocused) { _, focused in
            if !focused && text.isEmpty {
                isExpanded = false
            }
        }
    }

    private func expand() {
        isExpanded = true
        // Focus once the field exists.
        DispatchQueue.main.async {
            isFocused = true
        }
    }

    private func collapse() {
        text = ""
        isFocused = false
        isExpanded = false
    }
}
