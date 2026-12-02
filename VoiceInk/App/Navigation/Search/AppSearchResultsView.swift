import SwiftUI

/// What the content area shows while the sidebar search field has text: matching settings
/// and features, grouped under the page they live on.
struct AppSearchResultsView: View {
    let query: String
    let results: [AppSearchResult]
    /// The row ↑ ↓ in the search field have moved to; Return opens it.
    let selectedIndex: Int
    let onOpen: (AppSearchResult) -> Void

    private var tokens: [String] {
        AppSearchIndex.tokens(in: query)
    }

    private struct Item: Identifiable {
        /// Position in `results`, which is the order ↑ ↓ move through.
        let index: Int
        let result: AppSearchResult
        var id: String { result.id }
    }

    private struct PageGroup: Identifiable {
        let page: ViewType
        var items: [Item]
        var id: ViewType { page }
    }

    /// Consecutive results on the same page, which `results` already keeps together.
    private var groups: [PageGroup] {
        var groups: [PageGroup] = []
        for (index, result) in results.enumerated() {
            let item = Item(index: index, result: result)
            if groups.last?.page == result.page {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append(PageGroup(page: result.page, items: [item]))
            }
        }
        return groups
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Results for “\(query)”")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(AppTheme.Text.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityAddTraits(.isHeader)

                    if results.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                    } else {
                        ForEach(groups) { group in
                            section(page: group.page, items: group.items)
                        }
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 28)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: selectedIndex) { _, index in
                guard results.indices.contains(index) else { return }
                proxy.scrollTo(results[index].id)
            }
        }
    }

    private func section(page: ViewType, items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SidebarIconTile(systemName: page.icon, background: page.sidebarTint, size: 18)
                    .accessibilityHidden(true)
                Text(page.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item.id != items.first?.id {
                        Divider()
                            .padding(.leading, 14)
                    }
                    row(item.result, isSelected: item.index == selectedIndex)
                        .id(item.result.id)
                }
            }
            .appGroupedCard(cornerRadius: 12)
        }
    }

    private func row(_ result: AppSearchResult, isSelected: Bool) -> some View {
        Button {
            onOpen(result)
        } label: {
            HStack(spacing: 12) {
                Text(highlighted(result.section == nil ? String(localized: "Open \(result.title)") : result.title))
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                if let section = result.section {
                    Text(section)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(isSelected ? Color(nsColor: .unemphasizedSelectedContentBackgroundColor) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The title with the typed words in bold, so it's clear why it matched.
    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        for token in tokens {
            var searchStart = attributed.startIndex
            while searchStart < attributed.endIndex,
                let range = attributed[searchStart...].range(
                    of: token,
                    options: [.caseInsensitive, .diacriticInsensitive]
                )
            {
                attributed[range].inlinePresentationIntent = .stronglyEmphasized
                searchStart = range.upperBound
            }
        }
        return attributed
    }
}
