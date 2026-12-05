import SwiftUI

struct TriggerPickerPopover: View {
    let installedApps: [InstalledAppInfo]
    let isLoadingApps: Bool
    let currentModeId: UUID
    @Binding var appConfigs: [AppConfig]
    @Binding var websiteConfigs: [URLConfig]
    @Binding var triggerGroups: [ModeTriggerGroup]
    @Binding var triggerWords: [String]
    @Binding var searchText: String
    let cleanURL: (String) -> String

    @FocusState private var isSearchFieldFocused: Bool

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var snapshot: TriggerSnapshot {
        TriggerSnapshot(
            appConfigs: appConfigs,
            websiteConfigs: websiteConfigs,
            triggerGroups: triggerGroups,
            cleanURL: cleanURL
        )
    }

    private var filteredApps: [InstalledAppInfo] {
        guard !query.isEmpty else { return installedApps }
        return installedApps.compactMap { app -> (app: InstalledAppInfo, rank: Int)? in
            guard let rank = appSearchRank(app, matching: query) else { return nil }
            return (app, rank)
        }
        .sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            return lhs.app.name.localizedStandardCompare(rhs.app.name) == .orderedAscending
        }
        .map { $0.app }
    }

    private func appSearchRank(_ app: InstalledAppInfo, matching query: String) -> Int? {
        let term = query.lowercased()
        let name = app.name.lowercased()
        let bundleId = app.bundleId.lowercased()

        if name == term { return 0 }
        if name.hasPrefix(term) { return 1 }
        if name.contains(term) { return 2 }
        if bundleId.hasPrefix(term) { return 3 }
        if bundleId.contains(term) { return 4 }

        return nil
    }

    private var websiteCandidate: String {
        cleanURL(query)
    }

    private var canOfferWebsite: Bool {
        isWebsiteLike(websiteCandidate)
    }

    private var otherConfigurations: [ModeConfig] {
        ModeManager.shared.configurations.filter { $0.id != currentModeId }
    }

    private var isWebsiteAlreadyAdded: Bool {
        snapshot.websites.contains(websiteCandidate)
    }

    private var canOfferTriggerWord: Bool {
        !query.isEmpty && !isWebsiteLike(websiteCandidate)
    }

    private var isTriggerWordAlreadyAdded: Bool {
        triggerWords.contains { $0.localizedCaseInsensitiveCompare(query) == .orderedSame }
    }

    private var triggerWordClaimedByOtherMode: ModeConfig? {
        otherConfigurations.first { mode in
            mode.triggerWords.contains { $0.localizedCaseInsensitiveCompare(query) == .orderedSame }
        }
    }

    private func appClaimedByOtherMode(_ bundleId: String) -> ModeConfig? {
        otherConfigurations.first { mode in
            mode.allAppConfigs.contains { $0.bundleIdentifier == bundleId }
        }
    }

    private var websiteClaimedByOtherMode: ModeConfig? {
        otherConfigurations.first { mode in
            mode.allURLConfigs.contains { cleanURL($0.url) == websiteCandidate }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField
            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if query.isEmpty {
                        suggestedGroups
                    }

                    if canOfferWebsite {
                        websiteCandidateRow
                            .appGroupedCard()
                    } else if canOfferTriggerWord {
                        triggerWordCandidateRow
                            .appGroupedCard()
                    }

                    appList
                }
                .padding(10)
            }
        }
        .frame(width: 340, height: 440)
        .onAppear {
            DispatchQueue.main.async {
                isSearchFieldFocused = true
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(AppTheme.Text.secondary)
                .font(.system(size: 12))

            TextField("Search apps, website, or trigger word...", text: $searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFieldFocused)
                .onSubmit(submitSearch)

            if !searchText.isEmpty {
                Button(action: { searchText = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(AppTheme.Text.secondary)
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var suggestedGroups: some View {
        VStack(alignment: .leading, spacing: 6) {
            TriggerListHeading(title: "Suggested")

            VStack(spacing: 0) {
                ForEach(Array(TriggerTemplateCatalog.templates.enumerated()), id: \.element.id) { index, template in
                    let isAdded = snapshot.templateIds.contains(template.id)
                    let group = templateGroup(for: template, isAdded: isAdded)

                    TriggerTemplateRow(
                        template: template,
                        group: group,
                        isAdded: isAdded,
                        isLoadingApps: isLoadingApps,
                        onToggle: { group in
                            toggleTemplateGroup(group, templateId: template.id)
                        }
                    )
                    .listDivider(index > 0)
                }
            }
            .appGroupedCard()
        }
    }

    private func templateGroup(for template: TriggerTemplate, isAdded: Bool) -> ModeTriggerGroup {
        if isAdded, let selectedGroup = selectedTemplateGroup(template.id) {
            return selectedGroup
        }

        return availableTemplateGroup(for: template)
    }

    private func availableTemplateGroup(for template: TriggerTemplate) -> ModeTriggerGroup {
        template.availableGroup(
            installedApps: installedApps,
            existingAppBundleIds: snapshot.appBundleIds,
            existingWebsites: snapshot.websites,
            cleanURL: cleanURL
        )
    }

    private func selectedTemplateGroup(_ templateId: String) -> ModeTriggerGroup? {
        triggerGroups.first { $0.templateId == templateId }
    }

    @ViewBuilder
    private var appList: some View {
        if isLoadingApps && installedApps.isEmpty {
            loadingState
        } else if filteredApps.isEmpty {
            if !canOfferWebsite {
                emptyState
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                TriggerListHeading(title: "Apps")

                LazyVStack(spacing: 0) {
                    ForEach(Array(filteredApps.enumerated()), id: \.element.bundleId) { index, app in
                        appRow(app)
                            .listDivider(index > 0)
                    }
                }
                .appGroupedCard()
            }
        }
    }

    private var websiteCandidateRow: some View {
        let claimedBy = websiteClaimedByOtherMode

        return triggerCandidateRow(
            systemName: "globe",
            isSelected: isWebsiteAlreadyAdded,
            claimedBy: claimedBy,
            unavailableMessage: "Each website can only belong to one mode",
            addTitle: "Add website",
            removeTitle: "Remove website",
            detail: websiteCandidate,
            action: toggleWebsiteCandidate
        )
    }

    private func triggerCandidateRow(
        systemName: String,
        isSelected: Bool,
        claimedBy: ModeConfig?,
        unavailableMessage: LocalizedStringKey,
        addTitle: LocalizedStringKey,
        removeTitle: LocalizedStringKey,
        detail: String,
        action: @escaping () -> Void
    ) -> some View {
        let isUnavailable = claimedBy != nil && !isSelected

        return TriggerListRow(
            title: isUnavailable
                ? Text("Already used by \"\(claimedBy?.name ?? "")\"")
                : Text(isSelected ? removeTitle : addTitle),
            subtitle: isUnavailable ? Text(unavailableMessage) : Text(detail),
            state: isSelected ? .added : (isUnavailable ? .unavailable : .addable),
            action: action
        ) {
            TriggerSymbol(systemName: systemName)
        }
    }

    private func appRow(_ app: InstalledAppInfo) -> some View {
        let isSelected = snapshot.appBundleIds.contains(app.bundleId)
        let claimedBy = isSelected ? nil : appClaimedByOtherMode(app.bundleId)

        return TriggerListRow(
            title: Text(app.name),
            subtitle: claimedBy.map { Text("Used by \"\($0.name)\"") },
            state: isSelected ? .added : (claimedBy == nil ? .addable : .unavailable),
            action: { toggleApp(app) }
        ) {
            Image(nsImage: app.icon)
                .resizable()
                .frame(width: 28, height: 28)
        }
    }

    private var emptyState: some View {
        Text(query.isEmpty ? LocalizedStringKey("No apps found") : LocalizedStringKey("No matching apps"))
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Loading apps")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    private func toggleTemplateGroup(_ group: ModeTriggerGroup, templateId: String) {
        if triggerGroups.contains(where: { $0.templateId == templateId }) {
            triggerGroups.removeAll { $0.templateId == templateId }
        } else {
            addTemplateGroup(group)
        }
    }

    private func addTemplateGroup(_ group: ModeTriggerGroup) {
        let currentSnapshot = snapshot
        var availableGroup = group
        availableGroup.appConfigs = group.appConfigs.filter {
            !currentSnapshot.appBundleIds.contains($0.bundleIdentifier)
        }
        availableGroup.urlConfigs = group.urlConfigs.filter {
            !currentSnapshot.websites.contains(cleanURL($0.url))
        }

        guard !availableGroup.isEmpty else { return }
        triggerGroups.append(availableGroup)
    }

    private var triggerWordCandidateRow: some View {
        let claimedBy = triggerWordClaimedByOtherMode

        return triggerCandidateRow(
            systemName: "mic.fill",
            isSelected: isTriggerWordAlreadyAdded,
            claimedBy: claimedBy,
            unavailableMessage: "Each trigger word can only belong to one mode",
            addTitle: "Add trigger word",
            removeTitle: "Remove trigger word",
            detail: String(localized: "Say \"\(query)\" to activate this mode"),
            action: toggleTriggerWordCandidate
        )
    }

    private func submitSearch() {
        if canOfferWebsite {
            addWebsiteIfPossible()
        } else if canOfferTriggerWord {
            addTriggerWordIfPossible()
        }
    }

    private func addTriggerWordIfPossible() {
        guard canOfferTriggerWord, !isTriggerWordAlreadyAdded, triggerWordClaimedByOtherMode == nil else { return }
        let normalized = ModeConfig.normalizedTriggerWords([query]).first ?? query
        triggerWords.append(normalized)
        searchText = ""
    }

    private func toggleTriggerWordCandidate() {
        guard canOfferTriggerWord else { return }
        if isTriggerWordAlreadyAdded {
            triggerWords.removeAll { $0.localizedCaseInsensitiveCompare(query) == .orderedSame }
        } else {
            addTriggerWordIfPossible()
        }
    }

    private func addWebsiteIfPossible() {
        guard canOfferWebsite, !isWebsiteAlreadyAdded, websiteClaimedByOtherMode == nil else { return }
        websiteConfigs.append(URLConfig(url: websiteCandidate))
        searchText = ""
    }

    private func toggleWebsiteCandidate() {
        guard canOfferWebsite else { return }
        if isWebsiteAlreadyAdded {
            removeWebsite(websiteCandidate)
        } else {
            addWebsiteIfPossible()
        }
    }

    private func toggleApp(_ app: InstalledAppInfo) {
        if snapshot.appBundleIds.contains(app.bundleId) {
            removeApp(bundleId: app.bundleId)
        } else {
            appConfigs.append(AppConfig(bundleIdentifier: app.bundleId, appName: app.name))
        }
    }

    private func removeApp(bundleId: String) {
        appConfigs.removeAll { $0.bundleIdentifier == bundleId }
        for index in triggerGroups.indices {
            triggerGroups[index].appConfigs.removeAll { $0.bundleIdentifier == bundleId }
        }
        triggerGroups.removeAll { $0.isEmpty }
    }

    private func removeWebsite(_ website: String) {
        let cleanedWebsite = cleanURL(website)
        websiteConfigs.removeAll { cleanURL($0.url) == cleanedWebsite }
        for index in triggerGroups.indices {
            triggerGroups[index].urlConfigs.removeAll { cleanURL($0.url) == cleanedWebsite }
        }
        triggerGroups.removeAll { $0.isEmpty }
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
