import SwiftUI

struct TriggerGroupEditorView: View {
    @Binding var group: ModeTriggerGroup
    let installedApps: [InstalledAppInfo]
    let reservedAppBundleIds: Set<String>
    let reservedWebsites: Set<String>
    let cleanURL: (String) -> String

    @State private var searchText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            Divider()
            addTriggerField
        }
        .frame(width: 340, height: 420)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
            Text("Edit the apps and websites in this group.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }

    private var content: some View {
        ScrollView {
            if group.isEmpty {
                Text("No triggers in this group")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(group.appConfigs.enumerated()), id: \.element.id) { index, appConfig in
                        groupAppRow(appConfig)
                            .listDivider(index > 0)
                    }

                    ForEach(Array(group.urlConfigs.enumerated()), id: \.element.id) { index, urlConfig in
                        groupWebsiteRow(urlConfig)
                            .listDivider(index > 0 || !group.appConfigs.isEmpty)
                    }
                }
                .appGroupedCard()
                .padding(10)
            }
        }
    }

    private var addTriggerField: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))

                TextField("Add app or website...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit(addWebsiteIfPossible)

                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if canOfferWebsite || !suggestedApps.isEmpty {
                VStack(spacing: 0) {
                    if canOfferWebsite {
                        websiteSuggestionRow
                    }

                    ForEach(Array(suggestedApps.enumerated()), id: \.element.bundleId) { index, app in
                        TriggerListRow(title: Text(app.name), state: .addable, action: { addApp(app) }) {
                            Image(nsImage: app.icon)
                                .resizable()
                                .frame(width: 28, height: 28)
                        }
                        .listDivider(index > 0 || canOfferWebsite)
                    }
                }
                .appGroupedCard()
                .padding([.horizontal, .bottom], 10)
            }
        }
    }

    private var suggestedApps: [InstalledAppInfo] {
        Array(filteredApps.prefix(4))
    }

    private var websiteSuggestionRow: some View {
        TriggerListRow(
            title: Text(String(format: String(localized: "Add %@"), websiteCandidate)),
            state: .addable,
            action: addWebsiteIfPossible
        ) {
            TriggerSymbol(systemName: "globe")
        }
    }

    private func groupAppRow(_ appConfig: AppConfig) -> some View {
        HStack(spacing: 10) {
            TriggerAppIcon(bundleId: appConfig.bundleIdentifier, size: 28)
            Text(appConfig.appName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            TriggerRemoveButton {
                group.appConfigs.removeAll { $0.id == appConfig.id }
            }
        }
        .padding(.horizontal, ModelCatalogLayout.rowInset)
        .padding(.vertical, 8)
    }

    private func groupWebsiteRow(_ urlConfig: URLConfig) -> some View {
        HStack(spacing: 10) {
            TriggerSymbol(systemName: "globe")
            Text(urlConfig.url)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            TriggerRemoveButton {
                group.urlConfigs.removeAll { $0.id == urlConfig.id }
            }
        }
        .padding(.horizontal, ModelCatalogLayout.rowInset)
        .padding(.vertical, 8)
    }

    private var filteredApps: [InstalledAppInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return installedApps.filter { app in
            !group.appConfigs.contains(where: { $0.bundleIdentifier == app.bundleId })
                && !reservedAppBundleIds.contains(app.bundleId)
                && (app.name.localizedCaseInsensitiveContains(query)
                    || app.bundleId.localizedCaseInsensitiveContains(query))
        }
    }

    private var websiteCandidate: String {
        cleanURL(searchText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var canOfferWebsite: Bool {
        isWebsiteLike(websiteCandidate) && !reservedWebsites.contains(websiteCandidate)
            && !group.urlConfigs.contains(where: { cleanURL($0.url) == websiteCandidate })
    }

    private func addApp(_ app: InstalledAppInfo) {
        guard !reservedAppBundleIds.contains(app.bundleId),
            !group.appConfigs.contains(where: { $0.bundleIdentifier == app.bundleId })
        else { return }
        group.appConfigs.append(AppConfig(bundleIdentifier: app.bundleId, appName: app.name))
        searchText = ""
    }

    private func addWebsiteIfPossible() {
        guard canOfferWebsite else { return }
        group.urlConfigs.append(URLConfig(url: websiteCandidate))
        searchText = ""
    }

    private func isWebsiteLike(_ value: String) -> Bool {
        guard !value.isEmpty,
            value.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
            value.rangeOfCharacter(from: .alphanumerics) != nil
        else {
            return false
        }

        return value.contains(".") || value.contains(":") || value == "localhost"
    }
}
