// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Interactive sandbox browser sheet for picking
// custom ad cache directories / config files (e.g. apps not covered by built-in rules).
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import SwiftUI

struct PickedAdTarget: Equatable {
    let path: String
    let suggestedNote: String
}

private enum PickerRoute: Hashable {
    case directory(path: String, title: String, containerRoot: String, containerTitle: String)
}

private enum PickerContainerScope: String, CaseIterable, Identifiable {
    case apps = "应用沙盒"
    case groups = "共享容器"

    var id: String { rawValue }
}

struct SandboxAdTargetPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var vm: AdLockViewModel
    @ObservedObject var browserVM: SandboxBrowserViewModel

    let onSelect: (PickedAdTarget) -> Void

    @State private var pickerPath: [PickerRoute] = []
    @State private var scope: PickerContainerScope = .apps
    @State private var searchText = ""

    private var baseContainers: [ContainerInfo] {
        let raw = (scope == .apps) ? browserVM.appContainers : browserVM.appGroupContainers
        let selfBundle = Bundle.main.bundleIdentifier ?? "com.muzifafa.adlock"
        return raw.filter { container in
            if let id = container.identifier,
               AdRules.shouldSkipContainer(
                   identifier: id,
                   isAppGroup: container.isAppGroup,
                   selfBundleID: selfBundle
               ) {
                return false
            }
            return true
        }
    }

    private var filteredContainers: [ContainerInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return baseContainers }
        return baseContainers.filter { container in
            browserVM.friendlyTitle(for: container).localizedCaseInsensitiveContains(query)
                || (container.identifier ?? "").localizedCaseInsensitiveContains(query)
                || container.rootPath.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack(path: $pickerPath) {
            List {
                if !vm.carrierReady {
                    Section {
                        Label("carrier 未就绪，请先设置 carrier 文件夹后再浏览其他应用的沙盒。",
                              systemImage: "exclamationmark.shield.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                } else {
                    Section {
                        Picker("容器类型", selection: $scope) {
                            ForEach(PickerContainerScope.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        Text("先选择目标应用（例如搜索「钉钉」），进入其沙盒浏览并点「选定」即可自动填入路径。")
                    }

                    Section {
                        if browserVM.isLoadingContainers && baseContainers.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在读取应用容器…")
                                    .foregroundStyle(.secondary)
                            }
                        } else if filteredContainers.isEmpty {
                            if !searchText.isEmpty {
                                ContentUnavailableView.search
                            } else {
                                ContentUnavailableView(
                                    "暂无可浏览的容器",
                                    systemImage: "app.dashed",
                                    description: Text("请下拉刷新或检查 carrier 授权状态。")
                                )
                            }
                        } else {
                            ForEach(filteredContainers) { container in
                                let title = browserVM.friendlyTitle(for: container)
                                NavigationLink(value: PickerRoute.directory(
                                    path: container.rootPath,
                                    title: title,
                                    containerRoot: container.rootPath,
                                    containerTitle: title
                                )) {
                                    SandboxContainerRowContent(
                                        container: container,
                                        title: title,
                                        subtitle: browserVM.subtitle(for: container),
                                        adEntry: nil,
                                        isFavorite: browserVM.isFavorite(path: container.rootPath)
                                    )
                                }
                            }
                        }
                    } header: {
                        Text("\(scope.rawValue)（\(filteredContainers.count)）")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("选择广告目录 / 文件")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索应用名称、Bundle ID，如 钉钉")
            .refreshable {
                browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("刷新", systemImage: "arrow.clockwise") {
                        browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
                    }
                    .disabled(!vm.carrierReady || browserVM.isLoadingContainers)
                }
            }
            .navigationDestination(for: PickerRoute.self) { route in
                switch route {
                case .directory(let path, let title, let containerRoot, let containerTitle):
                    SandboxPickerDirectoryView(
                        browserVM: browserVM,
                        pickerPath: $pickerPath,
                        directoryPath: path,
                        displayTitle: title,
                        containerRoot: containerRoot,
                        containerTitle: containerTitle,
                        onSelect: { picked in
                            onSelect(picked)
                            dismiss()
                        }
                    )
                }
            }
            .onAppear {
                if !browserVM.hasLoadedContainers && vm.carrierReady {
                    browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore)
                }
            }
        }
    }
}

// MARK: - Picker directory browser

private struct SandboxPickerDirectoryView: View {
    @EnvironmentObject private var vm: AdLockViewModel
    @ObservedObject var browserVM: SandboxBrowserViewModel
    @Binding var pickerPath: [PickerRoute]

    let directoryPath: String
    let displayTitle: String
    let containerRoot: String
    let containerTitle: String
    let onSelect: (PickedAdTarget) -> Void

    @State private var snapshot: SandboxDirectorySnapshot?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var searchText = ""
    @State private var showHidden = false
    @State private var previewItem: SandboxItem?

    private var canonicalPath: String {
        AdPath.canonical(directoryPath)
    }

    private var currentRestriction: String? {
        AdLockEngine.customTargetRestrictionReason(forPath: canonicalPath)
    }

    private var currentRelativePath: String {
        let root = AdPath.canonical(containerRoot)
        if canonicalPath == root { return "" }
        if canonicalPath.hasPrefix(root + "/") {
            return String(canonicalPath.dropFirst(root.count + 1))
        }
        return displayTitle
    }

    private var breadcrumbs: [SandboxBreadcrumb] {
        let root = AdPath.canonical(containerRoot)
        var crumbs = [
            SandboxBreadcrumb(
                title: containerTitle,
                path: root,
                containerRoot: root,
                containerTitle: containerTitle
            )
        ]
        if canonicalPath != root && canonicalPath.hasPrefix(root + "/") {
            let rel = String(canonicalPath.dropFirst(root.count + 1))
            var cursor = root
            for part in rel.split(separator: "/").map(String.init) {
                cursor = AdPath.joining(cursor, part)
                crumbs.append(
                    SandboxBreadcrumb(
                        title: part,
                        path: cursor,
                        containerRoot: root,
                        containerTitle: containerTitle
                    )
                )
            }
        }
        return crumbs
    }

    private var displayedItems: [SandboxItem] {
        guard let snapshot else { return [] }
        var items = snapshot.items
        if !showHidden {
            items = items.filter { !$0.isHidden }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            items = items.filter { $0.name.localizedCaseInsensitiveContains(query) }
        }
        return items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SandboxBreadcrumbBar(
                breadcrumbs: breadcrumbs,
                currentPath: canonicalPath,
                onSelect: { crumb in
                    popPickerTo(crumb.path)
                },
                onCopyPath: {
                    browserVM.copyToClipboard(canonicalPath, toast: "已复制路径")
                }
            )
            Divider()
            contentView
        }
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "筛选当前目录")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("选项", systemImage: "ellipsis.circle") {
                    Toggle("显示隐藏文件", isOn: $showHidden)
                    Button("刷新", systemImage: "arrow.clockwise") {
                        Task { await loadDirectory() }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomSelectionBar
        }
        .task(id: canonicalPath) {
            await loadDirectory()
        }
        .sheet(item: $previewItem) { item in
            SandboxFileViewerSheet(
                item: item,
                provider: vm.provider,
                browserVM: browserVM
            )
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if isLoading && snapshot == nil {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在读取目录…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let loadError, snapshot == nil {
            ContentUnavailableView {
                Label("无法读取目录", systemImage: "lock.fill")
            } description: {
                Text(loadError)
            } actions: {
                Button("重试", systemImage: "arrow.clockwise") {
                    Task { await loadDirectory() }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if displayedItems.isEmpty {
            if !searchText.isEmpty {
                ContentUnavailableView.search
            } else {
                ContentUnavailableView(
                    "文件夹为空",
                    systemImage: "folder",
                    description: Text(currentRestriction == nil
                        ? "如果这是广告缓存目录，可直接点下方按钮选定它。"
                        : "此目录内暂无子文件或文件夹。")
                )
            }
        } else {
            List {
                ForEach(displayedItems) { item in
                    pickerRow(item)
                }
            }
            .listStyle(.plain)
            .refreshable {
                await loadDirectory()
            }
        }
    }

    @ViewBuilder
    private func pickerRow(_ item: SandboxItem) -> some View {
        let canPick = item.canSendToAdLock && (item.isDirectory || item.isRegularFile)
        HStack(spacing: 10) {
            if item.isDirectory {
                NavigationLink(value: PickerRoute.directory(
                    path: item.path,
                    title: item.name,
                    containerRoot: containerRoot,
                    containerTitle: containerTitle
                )) {
                    SandboxItemRowContent(item: item)
                }
            } else {
                Button {
                    if item.isRegularFile {
                        previewItem = item
                    }
                } label: {
                    SandboxItemRowContent(item: item)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if canPick {
                Button("选定") {
                    onSelect(
                        PickedAdTarget(
                            path: item.path,
                            suggestedNote: "\(containerTitle) · \(item.name)"
                        )
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.orange)
            }
        }
    }

    private var bottomSelectionBar: some View {
        VStack(spacing: 8) {
            Divider()
            if currentRestriction == nil {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.orange)
                        Text(currentRelativePath.isEmpty ? displayTitle : currentRelativePath)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if snapshot?.hasSentinel == true {
                            Text("已锁")
                                .font(.caption.bold())
                                .foregroundStyle(.green)
                        }
                    }
                    Button {
                        onSelect(
                            PickedAdTarget(
                                path: canonicalPath,
                                suggestedNote: "\(containerTitle) · \(displayTitle)"
                            )
                        )
                    } label: {
                        Label("选定当前目录「\(displayTitle)」作为广告目录", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.regular)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text(currentRelativePath.isEmpty
                         ? "当前位于「\(containerTitle)」容器根目录，请点进 Documents / Library / Caches 等目录继续选择具体广告目录。"
                         : "「\(currentRelativePath)」为受保护目录，不能整目录锁定；请继续点进其子目录再选定。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(.bar)
    }

    private func popPickerTo(_ targetPath: String) {
        let canon = AdPath.canonical(targetPath)
        guard let idx = pickerPath.firstIndex(where: { route in
            if case .directory(let path, _, _, _) = route {
                return AdPath.canonical(path) == canon
            }
            return false
        }) else { return }
        if idx + 1 < pickerPath.count {
            pickerPath = Array(pickerPath.prefix(idx + 1))
        }
    }

    private func loadDirectory() async {
        isLoading = true
        loadError = nil
        do {
            snapshot = try await SandboxFileService.shared.listDirectory(
                provider: vm.provider,
                path: canonicalPath,
                containerRoot: containerRoot
            )
            isLoading = false
        } catch {
            loadError = error.localizedDescription
            isLoading = false
        }
    }
}
