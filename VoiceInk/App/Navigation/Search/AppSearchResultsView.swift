import SwiftUI

struct AppSearchResultsView: View {
    let query: String
    let results: [AppSearchResult]
    let selectedIndex: Int
    let onOpen: (AppSearchResult) -> Void

    private var tokens: [String] {
        AppSearchIndex.tokens(in: query)
    }

    private struct Item: Identifiable {
        let index: Int
        let result: AppSearchResult
        var id: String { result.id }
    }

    private struct PageGroup: Identifiable {
        let page: ViewType
        var items: [Item]
        var id: ViewType { page }
    }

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

    // Laid out like SettingsPage, so the title stays put when a search starts.
    var body: some View {
        VStack(spacing: 0) {
            AppScreenHeader(title: "Results for “\(query)”")

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: SettingsLayout.sectionSpacing) {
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
                    .frame(maxWidth: SettingsLayout.maxContentWidth, alignment: .topLeading)
                    .padding(.horizontal, SettingsLayout.pageInset)
                    .padding(.top, 6)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .onChange(of: selectedIndex) { _, index in
                    guard results.indices.contains(index) else { return }
                    proxy.scrollTo(results[index].id)
                }
            }
        }
    }

    private func section(page: ViewType, items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SidebarIconTile(systemName: page.icon, background: page.sidebarTint, size: 18)
                    .accessibilityHidden(true)
                Text(page.title)
                    .font(.body.weight(.semibold))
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
            .appGroupedCard()
        }
    }

    private func row(_ result: AppSearchResult, isSelected: Bool) -> some View {
        Button {
            onOpen(result)
        } label: {
            HStack(spacing: 12) {
                Text(highlighted(result.section == nil ? String(localized: "Open \(result.title)") : result.title))
                    .font(.body)
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                if let section = result.section {
                    Text(section)
                        .font(.callout)
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.Text.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(isSelected ? AppTheme.Selection.unemphasized : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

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
