// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Apple Files-style root "Browse" tab.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import SwiftUI
import UIKit

struct SandboxBrowserTab: View {
    @EnvironmentObject private var vm: AdLockViewModel
    @ObservedObject var browserVM: SandboxBrowserViewModel

    @State private var searchText = ""
    @State private var showJumpPathSheet = false
    @State private var onlyAppsWithAdTargets = false
    @State private var locationsExpanded = true
    @State private var favoritesExpanded = true
    @State private var appsExpanded = true

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var queryLooksLikePath: Bool {
        trimmedQuery.hasPrefix("/")
    }

    private var adEntryMap: [String: AdContainerEntry] {
        Dictionary(uniqueKeysWithValues: vm.entries.map { ($0.container.rootPath, $0) })
    }

    private var filteredApps: [ContainerInfo] {
        var list = browserVM.appContainers
        if onlyAppsWithAdTargets {
            let map = adEntryMap
            list = list.filter { !(map[$0.rootPath]?.items.isEmpty ?? true) }
        }
        guard !trimmedQuery.isEmpty else { return list }
        return list.filter { container in
            browserVM.friendlyTitle(for: container).localizedCaseInsensitiveContains(trimmedQuery)
                || (container.identifier ?? "").localizedCaseInsensitiveContains(trimmedQuery)
                || container.rootPath.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var filteredGroups: [ContainerInfo] {
        guard !trimmedQuery.isEmpty else { return [] }
        return browserVM.appGroupContainers.filter { container in
            browserVM.friendlyTitle(for: container).localizedCaseInsensitiveContains(trimmedQuery)
                || (container.identifier ?? "").localizedCaseInsensitiveContains(trimmedQuery)
                || container.rootPath.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    var body: some View {
        NavigationStack(path: $browserVM.navigationPath) {
            List {
                if queryLooksLikePath {
                    directPathSearchSection
                }

                if !vm.carrierReady && trimmedQuery.isEmpty {
                    carrierNoticeSection
                }

                if trimmedQuery.isEmpty {
                    locationsSection
                    if !browserVM.favorites.isEmpty {
                        favoritesSection
                    }
                    appsQuickSection
                } else {
                    searchResultsSections
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("浏览")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "搜索应用、Bundle ID 或输入 / 路径")
            .refreshable {
                vm.refreshCarrier()
                browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("更多操作", systemImage: "ellipsis.circle") {
                        Button("直达路径…", systemImage: "arrow.right.circle") {
                            showJumpPathSheet = true
                        }
                        Button("刷新容器列表", systemImage: "arrow.clockwise") {
                            vm.refreshCarrier()
                            browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
                        }
                        .disabled(!vm.carrierReady || browserVM.isLoadingContainers)
                        Divider()
                        Toggle(
                            "显示系统容器（只读）",
                            isOn: Binding(
                                get: { browserVM.includeSystemContainers },
                                set: { browserVM.setIncludeSystemContainers($0, provider: vm.provider, logStore: vm.logStore) }
                            )
                        )
                    }
                }
            }
            .navigationDestination(for: SandboxRoute.self) { route in
                switch route {
                case .appContainers:
                    SandboxContainerListView(
                        browserVM: browserVM,
                        isAppGroup: false
                    )
                case .appGroupContainers:
                    SandboxContainerListView(
                        browserVM: browserVM,
                        isAppGroup: true
                    )
                case .directory(let path, let title, let containerRoot, let containerTitle):
                    SandboxDirectoryView(
                        browserVM: browserVM,
                        directoryPath: path,
                        displayTitle: title,
                        containerRoot: containerRoot,
                        containerTitle: containerTitle
                    )
                }
            }
            .sheet(isPresented: $showJumpPathSheet) {
                SandboxJumpPathSheet(browserVM: browserVM)
            }
            .onAppear {
                vm.refreshCarrier()
                if !vm.entries.isEmpty && !browserVM.hasLoadedContainers {
                    browserVM.syncFromAdScan(entries: vm.entries)
                }
                if vm.carrierReady && !browserVM.hasLoadedContainers {
                    browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = browserVM.toastMessage {
                SandboxToastBanner(message: toast)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - Sections

    private var directPathSearchSection: some View {
        Section("路径跳转") {
            let canOpen = SandboxFileService.canBrowsePath(trimmedQuery)
            Button {
                browserVM.openPath(trimmedQuery)
                searchText = ""
            } label: {
                HStack(spacing: 12) {
                    SandboxLocationIcon(systemName: "arrow.right.circle.fill", color: canOpen ? .blue : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(canOpen ? "前往此路径" : "路径超出允许浏览范围")
                            .font(.subheadline.bold())
                            .foregroundStyle(canOpen ? .primary : .secondary)
                        Text(trimmedQuery)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .disabled(!canOpen)
        }
    }

    private var carrierNoticeSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("设置 carrier 后可浏览其他应用沙盒")
                        .font(.subheadline.bold())
                    Text("当前仍可直接浏览「本应用沙盒 (AdLock)」。如需查看其他 App 的沙盒路径，请先选择 carrier 文件夹。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("选择 carrier 文件夹", systemImage: "folder.badge.plus") {
                FolderPickerPresenter.shared.present { url in
                    vm.setCarrier(url: url)
                    if vm.carrierReady {
                        browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
                    }
                }
            }
            .disabled(vm.isBusy)
        }
    }

    private var locationsSection: some View {
        Section(isExpanded: $locationsExpanded) {
            NavigationLink(value: SandboxRoute.appContainers) {
                SandboxLocationRow(
                    title: "应用沙盒",
                    subtitle: "Data/Application",
                    systemImage: "app.badge.fill",
                    color: .blue,
                    trailingText: containerCountText(browserVM.appContainers.count)
                )
            }
            .disabled(!vm.carrierReady)

            NavigationLink(value: SandboxRoute.appGroupContainers) {
                SandboxLocationRow(
                    title: "共享容器",
                    subtitle: "Shared/AppGroup",
                    systemImage: "square.stack.3d.up.fill",
                    color: .indigo,
                    trailingText: containerCountText(browserVM.appGroupContainers.count)
                )
            }
            .disabled(!vm.carrierReady)

            NavigationLink(value: SandboxRoute.directory(
                path: "/private/var/mobile/Media",
                title: "媒体目录",
                containerRoot: nil,
                containerTitle: nil
            )) {
                SandboxLocationRow(
                    title: "媒体目录",
                    subtitle: "/var/mobile/Media",
                    systemImage: "photo.on.rectangle.angled",
                    color: .teal,
                    trailingText: nil
                )
            }
            .disabled(!vm.carrierReady)

            NavigationLink(value: SandboxRoute.directory(
                path: "/private/var/mobile/Library",
                title: "用户资源库",
                containerRoot: nil,
                containerTitle: nil
            )) {
                SandboxLocationRow(
                    title: "用户资源库",
                    subtitle: "/var/mobile/Library",
                    systemImage: "books.vertical.fill",
                    color: .purple,
                    trailingText: nil
                )
            }
            .disabled(!vm.carrierReady)

            NavigationLink(value: SandboxRoute.directory(
                path: SandboxFileService.ownSandboxRoot,
                title: "AdLock 沙盒",
                containerRoot: SandboxFileService.ownSandboxRoot,
                containerTitle: "AdLock 沙盒"
            )) {
                SandboxLocationRow(
                    title: "本应用沙盒",
                    subtitle: "AdLock 本地容器",
                    systemImage: "shippingbox.fill",
                    color: .orange,
                    trailingText: "本地"
                )
            }

            Button {
                showJumpPathSheet = true
            } label: {
                SandboxLocationRow(
                    title: "直达路径…",
                    subtitle: "粘贴或输入 /private/var/…",
                    systemImage: "arrow.right.doc.on.clipboard",
                    color: .gray,
                    trailingText: nil
                )
            }
            .foregroundStyle(.primary)
        } header: {
            Text("位置")
        }
    }

    private var favoritesSection: some View {
        Section(isExpanded: $favoritesExpanded) {
            ForEach(browserVM.favorites) { fav in
                NavigationLink(value: SandboxRoute.directory(
                    path: fav.path,
                    title: fav.title,
                    containerRoot: fav.containerRoot,
                    containerTitle: fav.containerTitle
                )) {
                    HStack(spacing: 12) {
                        SandboxLocationIcon(systemName: "star.fill", color: .yellow)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fav.title)
                                .font(.body)
                                .lineLimit(1)
                            Text(fav.path)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .contextMenu {
                    Button("复制路径", systemImage: "doc.on.doc") {
                        browserVM.copyToClipboard(fav.path, toast: "已复制路径")
                    }
                    Button("移出收藏", systemImage: "star.slash", role: .destructive) {
                        browserVM.removeFavorite(fav)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("删除", systemImage: "trash", role: .destructive) {
                        browserVM.removeFavorite(fav)
                    }
                }
            }
        } header: {
            Text("个人收藏")
        }
    }

    private var appsQuickSection: some View {
        Section(isExpanded: $appsExpanded) {
            if !vm.carrierReady {
                Text("设置 carrier 后将在此列出所有第三方应用的沙盒入口。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if browserVM.isLoadingContainers && browserVM.appContainers.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在读取应用容器列表…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if filteredApps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(onlyAppsWithAdTargets ? "当前筛选下暂无含广告目标的应用" : "暂未读取到应用容器")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("重新读取容器列表", systemImage: "arrow.clockwise") {
                        browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
                    }
                }
            } else {
                if !vm.entries.isEmpty {
                    Toggle("仅显示已检出广告目标的应用", isOn: $onlyAppsWithAdTargets)
                        .font(.subheadline)
                }
                ForEach(filteredApps) { container in
                    containerNavigationRow(container)
                }
            }
        } header: {
            HStack {
                Text("应用沙盒")
                if !browserVM.appContainers.isEmpty {
                    Text("(\(filteredApps.count))")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var searchResultsSections: some View {
        if filteredApps.isEmpty && filteredGroups.isEmpty && !queryLooksLikePath {
            Section {
                ContentUnavailableView.search
            }
        } else {
            if !filteredApps.isEmpty {
                Section("应用沙盒（\(filteredApps.count)）") {
                    ForEach(filteredApps) { container in
                        containerNavigationRow(container)
                    }
                }
            }
            if !filteredGroups.isEmpty {
                Section("共享容器（\(filteredGroups.count)）") {
                    ForEach(filteredGroups) { container in
                        containerNavigationRow(container)
                    }
                }
            }
        }
    }

    private func containerNavigationRow(_ container: ContainerInfo) -> some View {
        let title = browserVM.friendlyTitle(for: container)
        let adEntry = adEntryMap[container.rootPath]
        return NavigationLink(value: SandboxRoute.directory(
            path: container.rootPath,
            title: title,
            containerRoot: container.rootPath,
            containerTitle: title
        )) {
            SandboxContainerRowContent(
                container: container,
                title: title,
                subtitle: browserVM.subtitle(for: container),
                adEntry: adEntry,
                isFavorite: browserVM.isFavorite(path: container.rootPath)
            )
        }
        .contextMenu {
            Button("复制沙盒根路径", systemImage: "doc.on.doc") {
                browserVM.copyToClipboard(container.rootPath, toast: "已复制容器路径")
            }
            if let id = container.identifier {
                Button("复制标识 (\(id))", systemImage: "tag") {
                    browserVM.copyToClipboard(id, toast: "已复制 Bundle ID")
                }
            }
            Button(
                browserVM.isFavorite(path: container.rootPath) ? "取消收藏" : "加入个人收藏",
                systemImage: browserVM.isFavorite(path: container.rootPath) ? "star.slash" : "star"
            ) {
                browserVM.toggleFavorite(
                    path: container.rootPath,
                    title: title,
                    containerRoot: container.rootPath,
                    containerTitle: title
                )
            }
        }
    }

    private func containerCountText(_ count: Int) -> String? {
        if !vm.carrierReady { return nil }
        if browserVM.isLoadingContainers && count == 0 { return "加载中…" }
        return browserVM.hasLoadedContainers ? "\(count)" : nil
    }
}

// MARK: - Reusable location & container rows

struct SandboxLocationIcon: View {
    let systemName: String
    let color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 7))
            .accessibilityHidden(true)
    }
}

struct SandboxLocationRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let color: Color
    let trailingText: String?

    var body: some View {
        HStack(spacing: 12) {
            SandboxLocationIcon(systemName: systemImage, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let trailingText {
                Text(trailingText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct SandboxContainerRowContent: View {
    let container: ContainerInfo
    let title: String
    let subtitle: String
    let adEntry: AdContainerEntry?
    let isFavorite: Bool

    private var iconTint: Color {
        if container.isUnknown { return .gray }
        if container.isAppGroup { return .indigo }
        let palette: [Color] = [.blue, .teal, .orange, .pink, .purple, .green, .cyan]
        let key = container.identifier ?? container.rootPath
        let hash = key.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }

    private var monogram: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(iconTint.gradient)
                    .frame(width: 36, height: 36)
                if container.isAppGroup {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                } else if container.isUnknown {
                    Image(systemName: "questionmark.app.dashed")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                } else {
                    Text(monogram)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.body)
                        .lineLimit(1)
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("已收藏")
                    }
                }
                Text(subtitle)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            if let adEntry, !adEntry.items.isEmpty {
                let lockedCount = adEntry.items.filter(\.isFullyLocked).count
                Text(lockedCount == adEntry.items.count
                     ? "已锁 \(lockedCount)"
                     : "\(lockedCount)/\(adEntry.items.count)")
                    .font(.caption.monospacedDigit().bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        (lockedCount == adEntry.items.count ? Color.green : Color.orange).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(lockedCount == adEntry.items.count ? .green : .orange)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Jump to path sheet

struct SandboxJumpPathSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var browserVM: SandboxBrowserViewModel

    @State private var inputPath = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(
                        "/private/var/mobile/Containers/Data/Application/…",
                        text: $inputPath,
                        axis: .vertical
                    )
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .lineLimit(2...5)

                    Button("从剪贴板粘贴", systemImage: "doc.on.clipboard") {
                        if let clip = UIPasteboard.general.string {
                            inputPath = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            errorMessage = nil
                        }
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("目标路径")
                } footer: {
                    Text("支持 /var/... 与 /private/var/... 两种写法，允许访问 Containers、Media、Library 及 AdLock 自身沙盒目录。")
                }

                Section("常用快捷路径") {
                    quickPathButton("所有应用容器", path: AdRules.appContainersRoot)
                    quickPathButton("所有共享容器 (AppGroup)", path: AdRules.appGroupContainersRoot)
                    quickPathButton("媒体目录 (Media)", path: "/private/var/mobile/Media")
                    quickPathButton("用户资源库 (Library)", path: "/private/var/mobile/Library")
                    quickPathButton("AdLock 自身沙盒", path: SandboxFileService.ownSandboxRoot)
                }
            }
            .navigationTitle("直达路径")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("前往") { openEnteredPath() }
                        .bold()
                        .disabled(inputPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if inputPath.isEmpty,
                   let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   clip.hasPrefix("/") {
                    inputPath = clip
                }
            }
        }
    }

    private func quickPathButton(_ label: String, path: String) -> some View {
        Button {
            inputPath = path
            errorMessage = nil
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .foregroundStyle(.primary)
                Text(path)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func openEnteredPath() {
        let trimmed = inputPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else {
            errorMessage = "请输入以 / 开头的绝对路径。"
            return
        }
        guard SandboxFileService.canBrowsePath(trimmed) else {
            errorMessage = "路径不在 hotd0g 允许范围内（仅支持 Containers、Media、Library 及本应用沙盒）。"
            return
        }
        dismiss()
        browserVM.openPath(trimmed)
    }
}

// MARK: - Toast banner

struct SandboxToastBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "checkmark.circle.fill")
            .font(.subheadline.bold())
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
            .accessibilityAddTraits(.isStaticText)
    }
}
