// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Apple Files-style directory browser view.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import SwiftUI
import UIKit

struct SandboxDirectoryView: View {
    @EnvironmentObject private var vm: AdLockViewModel
    @ObservedObject var browserVM: SandboxBrowserViewModel

    let directoryPath: String
    let displayTitle: String
    let containerRoot: String?
    let containerTitle: String?

    @AppStorage("com.muzifafa.adlock.sandboxViewMode") private var viewModeRaw = SandboxViewMode.list.rawValue
    @AppStorage("com.muzifafa.adlock.sandboxSortField") private var sortFieldRaw = SandboxSortField.name.rawValue
    @AppStorage("com.muzifafa.adlock.sandboxSortAscending") private var sortAscending = true
    @AppStorage("com.muzifafa.adlock.sandboxFoldersFirst") private var foldersFirst = true
    @AppStorage("com.muzifafa.adlock.sandboxShowHidden") private var showHiddenFiles = false

    @State private var snapshot: SandboxDirectorySnapshot?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var searchText = ""

    @State private var previewItem: SandboxItem?
    @State private var detailItem: SandboxItem?
    @State private var stagedShareURL: StagedFileURL?
    @State private var stagedQuickLookURL: StagedFileURL?
    @State private var isStagingExternal = false
    @State private var pendingCustomTarget: SandboxItem?
    @State private var pendingLockAndAddItem: SandboxItem?
    @State private var confirmLockCurrentDir = false
    @State private var confirmRestoreCurrentDir = false
    @State private var actionError: String?

    private var canSelectCurrentDirectory: Bool {
        !SandboxFileService.isInsideOwnSandbox(canonicalPath)
            && AdLockEngine.customTargetRestrictionReason(forPath: canonicalPath) == nil
    }

    private var currentDirIsLocked: Bool {
        guard let snapshot else { return false }
        if snapshot.hasSentinel { return true }
        if let mode = snapshot.posixMode, (mode & 0o222) == 0 { return true }
        return false
    }

    private var viewMode: SandboxViewMode {
        get { SandboxViewMode(rawValue: viewModeRaw) ?? .list }
    }

    private var sortField: SandboxSortField {
        get { SandboxSortField(rawValue: sortFieldRaw) ?? .name }
    }

    private var canonicalPath: String {
        AdPath.canonical(directoryPath)
    }

    private var relativeToContainer: String? {
        guard let root = containerRoot.map(AdPath.canonical) else { return nil }
        if canonicalPath == root { return "" }
        if canonicalPath.hasPrefix(root + "/") {
            return String(canonicalPath.dropFirst(root.count + 1))
        }
        return nil
    }

    private var breadcrumbs: [SandboxBreadcrumb] {
        if let root = containerRoot.map(AdPath.canonical) {
            let rootName = containerTitle ?? AdPath.lastComponent(root)
            var crumbs = [
                SandboxBreadcrumb(
                    title: rootName,
                    path: root,
                    containerRoot: root,
                    containerTitle: rootName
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
                            containerTitle: rootName
                        )
                    )
                }
            }
            return crumbs
        }

        // Non-container path (e.g. /private/var/mobile/Media/...)
        let parts = canonicalPath.split(separator: "/").map(String.init)
        var crumbs: [SandboxBreadcrumb] = []
        var cursor = ""
        for part in parts {
            cursor += "/" + part
            if SandboxFileService.canBrowsePath(cursor) {
                crumbs.append(
                    SandboxBreadcrumb(
                        title: part,
                        path: cursor,
                        containerRoot: nil,
                        containerTitle: nil
                    )
                )
            }
        }
        if crumbs.isEmpty {
            crumbs.append(
                SandboxBreadcrumb(
                    title: displayTitle,
                    path: canonicalPath,
                    containerRoot: nil,
                    containerTitle: nil
                )
            )
        }
        return crumbs
    }

    private var displayedItems: [SandboxItem] {
        guard let snapshot else { return [] }
        var items = snapshot.items
        if !showHiddenFiles {
            items = items.filter { !$0.isHidden }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            items = items.filter {
                $0.name.localizedCaseInsensitiveContains(query)
                    || $0.kindDescription.localizedCaseInsensitiveContains(query)
            }
        }
        return items.sorted { lhs, rhs in
            if foldersFirst && lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            let ordered: ComparisonResult
            switch sortField {
            case .name:
                ordered = lhs.name.localizedStandardCompare(rhs.name)
            case .date:
                let lDate = lhs.modifiedAt ?? .distantPast
                let rDate = rhs.modifiedAt ?? .distantPast
                if lDate == rDate {
                    ordered = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    ordered = lDate < rDate ? .orderedAscending : .orderedDescending
                }
            case .size:
                if lhs.sizeBytes == rhs.sizeBytes {
                    ordered = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    ordered = lhs.sizeBytes < rhs.sizeBytes ? .orderedAscending : .orderedDescending
                }
            case .kind:
                let lKind = lhs.isDirectory ? "" : lhs.fileExtension
                let rKind = rhs.isDirectory ? "" : rhs.fileExtension
                let cmp = lKind.localizedCaseInsensitiveCompare(rKind)
                ordered = cmp == .orderedSame ? lhs.name.localizedStandardCompare(rhs.name) : cmp
            }
            return sortAscending ? (ordered == .orderedAscending) : (ordered == .orderedDescending)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SandboxBreadcrumbBar(
                breadcrumbs: breadcrumbs,
                currentPath: canonicalPath,
                onSelect: { crumb in
                    if crumb.path != canonicalPath {
                        browserVM.popToPath(crumb.path)
                    }
                },
                onCopyPath: {
                    browserVM.copyToClipboard(canonicalPath, toast: "已复制当前目录路径")
                }
            )
            Divider()
            contentArea
        }
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "在「\(displayTitle)」中搜索")
        .toolbar {
            ToolbarTitleMenu {
                titleMenuContent
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("显示与排序", systemImage: "ellipsis.circle") {
                    optionsMenuContent
                }
            }
        }
        .task(id: canonicalPath) {
            await loadDirectory()
        }
        .safeAreaInset(edge: .bottom) {
            if canSelectCurrentDirectory && snapshot != nil {
                currentDirectoryAdLockBar
            }
        }
        .sheet(item: $previewItem) { item in
            SandboxFileViewerSheet(
                item: item,
                provider: vm.provider,
                browserVM: browserVM
            )
        }
        .sheet(item: $detailItem) { item in
            SandboxItemDetailSheet(
                item: item,
                browserVM: browserVM,
                onPreview: {
                    detailItem = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        previewItem = item
                    }
                },
                onQuickLook: {
                    detailItem = nil
                    stageAndQuickLook(item)
                },
                onShare: {
                    detailItem = nil
                    stageAndShare(item)
                },
                onAddToCustomAdLock: {
                    detailItem = nil
                    pendingCustomTarget = item
                },
                onAddAndLockImmediately: {
                    detailItem = nil
                    pendingLockAndAddItem = item
                }
            )
        }
        .sheet(item: $stagedShareURL) { staged in
            SandboxActivitySheet(fileURL: staged.url) {
                SandboxFileService.removeStagedCopy(at: staged.url)
            }
        }
        .sheet(item: $stagedQuickLookURL) { staged in
            SandboxQuickLookSheet(fileURL: staged.url) {
                SandboxFileService.removeStagedCopy(at: staged.url)
            }
        }
        .confirmationDialog(
            "加入自定义广告锁死列表？",
            isPresented: Binding(
                get: { pendingCustomTarget != nil },
                set: { if !$0 { pendingCustomTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingCustomTarget
        ) { target in
            Button("加入自定义锁死列表") {
                addToCustomAdLock(target, lockImmediately: false)
            }
            Button("加入并立即锁死", role: .destructive) {
                addToCustomAdLock(target, lockImmediately: true)
            }
            Button("取消", role: .cancel) {
                pendingCustomTarget = nil
            }
        } message: { target in
            Text("将通过 AdLock 安全校验并把「\(target.relativePath ?? target.name)」加入自定义广告目标；选择「加入并立即锁死」会清空内容并锁为只读。")
        }
        .confirmationDialog(
            "加入并立即锁死该目标？",
            isPresented: Binding(
                get: { pendingLockAndAddItem != nil },
                set: { if !$0 { pendingLockAndAddItem = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingLockAndAddItem
        ) { target in
            Button("立即清空并锁死", role: .destructive) {
                addToCustomAdLock(target, lockImmediately: true)
            }
            Button("取消", role: .cancel) {
                pendingLockAndAddItem = nil
            }
        } message: { target in
            Text("将把「\(target.relativePath ?? target.name)」加入自定义列表，清空其中广告素材并锁定权限（目录 0555 + sentinel，文件 0444）。随时可恢复读写。")
        }
        .confirmationDialog(
            "锁死当前目录「\(displayTitle)」？",
            isPresented: $confirmLockCurrentDir,
            titleVisibility: .visible
        ) {
            Button("加入自定义并立即锁死", role: .destructive) {
                lockCurrentDirectory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空「\(relativeToContainer ?? displayTitle)」内所有文件，写入 .erosion_adlock 哨兵并设为 0555 只读；随时可点「恢复读写」解锁。")
        }
        .confirmationDialog(
            "恢复当前目录「\(displayTitle)」读写权限？",
            isPresented: $confirmRestoreCurrentDir,
            titleVisibility: .visible
        ) {
            Button("立即恢复读写") {
                restoreCurrentDirectory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将把目录权限改回 0755 并删除 .erosion_adlock 哨兵。")
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
        .overlay {
            if isStagingExternal {
                ZStack {
                    Color.black.opacity(0.2).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在准备安全副本…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    // MARK: - Main content

    @ViewBuilder
    private var contentArea: some View {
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
                Label("无法打开目录", systemImage: "lock.fill")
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
                ContentUnavailableView {
                    Label("文件夹为空", systemImage: "folder")
                } description: {
                    if let snapshot, !showHiddenFiles, snapshot.items.contains(where: \.isHidden) {
                        Text("此文件夹中没有可见项目，但包含 \(snapshot.items.filter(\.isHidden).count) 个隐藏文件（例如 .erosion_adlock）。")
                    } else {
                        Text("此文件夹不包含任何文件或子文件夹。")
                    }
                } actions: {
                    if let snapshot, !showHiddenFiles, snapshot.items.contains(where: \.isHidden) {
                        Button("显示隐藏文件", systemImage: "eye") {
                            showHiddenFiles = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        } else {
            switch viewMode {
            case .list:
                listContent
            case .grid:
                gridContent
            }
        }
    }

    private var listContent: some View {
        List {
            if let snapshot, snapshot.isTruncated {
                Section {
                    Label(
                        "此目录共 \(snapshot.totalEntriesOnDisk) 项，当前显示前 \(snapshot.items.count) 项以保持流畅。",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            if let snapshot, snapshot.hasSentinel || (snapshot.posixMode.map { ($0 & 0o222) == 0 } ?? false) {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.hasSentinel ? "此目录已由 AdLock 防重建锁死" : "此目录当前为只读状态")
                                .font(.caption.bold())
                            if let mode = snapshot.posixMode {
                                Text("权限 \(String(format: "%04o", mode))" + (snapshot.hasSentinel ? " · 存在 .erosion_adlock 哨兵" : ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section {
                ForEach(displayedItems) { item in
                    itemListRow(item)
                }
            } footer: {
                directorySummaryFooter
            }
        }
        .listStyle(.plain)
        .refreshable {
            await loadDirectory()
        }
    }

    private var gridContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let snapshot, snapshot.isTruncated {
                    Label(
                        "此目录共 \(snapshot.totalEntriesOnDisk) 项，当前显示前 \(snapshot.items.count) 项。",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.top, 8)
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 96, maximum: 130), spacing: 14)],
                    spacing: 18
                ) {
                    ForEach(displayedItems) { item in
                        itemGridCell(item)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)

                directorySummaryFooter
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .refreshable {
            await loadDirectory()
        }
    }

    @ViewBuilder
    private func itemListRow(_ item: SandboxItem) -> some View {
        HStack(spacing: 10) {
            if item.isDirectory {
                NavigationLink(value: SandboxRoute.directory(
                    path: item.path,
                    title: item.name,
                    containerRoot: containerRoot ?? item.containerRoot,
                    containerTitle: containerTitle
                )) {
                    SandboxItemRowContent(item: item)
                }
            } else {
                Button {
                    handleItemTap(item)
                } label: {
                    SandboxItemRowContent(item: item)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Button("显示简介", systemImage: "info.circle") {
                detailItem = item
            }
            .labelStyle(.iconOnly)
            .font(.title3)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            .frame(minWidth: 44, minHeight: 44)
        }
        .contextMenu {
            itemContextMenu(item)
        }
    }

    @ViewBuilder
    private func itemGridCell(_ item: SandboxItem) -> some View {
        Group {
            if item.isDirectory {
                NavigationLink(value: SandboxRoute.directory(
                    path: item.path,
                    title: item.name,
                    containerRoot: containerRoot ?? item.containerRoot,
                    containerTitle: containerTitle
                )) {
                    SandboxItemGridCellView(item: item, provider: vm.provider)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    handleItemTap(item)
                } label: {
                    SandboxItemGridCellView(item: item, provider: vm.provider)
                }
                .buttonStyle(.plain)
            }
        }
        .contextMenu {
            itemContextMenu(item)
        }
    }

    @ViewBuilder
    private var directorySummaryFooter: some View {
        let count = displayedItems.count
        let directBytes = displayedItems.filter(\.isRegularFile).reduce(Int64(0)) { $0 + $1.sizeBytes }
        let sizeStr = ByteCountFormatter.string(fromByteCount: directBytes, countStyle: .file)
        HStack(spacing: 6) {
            Text("\(count) 个项目")
            if directBytes > 0 {
                Text("·")
                Text(sizeStr)
            }
            if let mode = snapshot?.posixMode {
                Text("·")
                Text(String(format: "%04o", mode))
                    .font(.system(.caption, design: .monospaced))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    // MARK: - Menus

    @ViewBuilder
    private var titleMenuContent: some View {
        Button("复制完整路径", systemImage: "doc.on.doc") {
            browserVM.copyToClipboard(canonicalPath, toast: "已复制完整路径")
        }
        if let rel = relativeToContainer, !rel.isEmpty {
            Button("复制容器内相对路径", systemImage: "text.badge.plus") {
                browserVM.copyToClipboard(rel, toast: "已复制相对路径")
            }
        }
        Button(
            browserVM.isFavorite(path: canonicalPath) ? "取消个人收藏" : "加入个人收藏",
            systemImage: browserVM.isFavorite(path: canonicalPath) ? "star.slash" : "star"
        ) {
            browserVM.toggleFavorite(
                path: canonicalPath,
                title: displayTitle,
                containerRoot: containerRoot,
                containerTitle: containerTitle
            )
        }
        Divider()
        Text(canonicalPath)
    }

    @ViewBuilder
    private var optionsMenuContent: some View {
        Picker("视图", selection: $viewModeRaw) {
            ForEach(SandboxViewMode.allCases) { mode in
                Label(mode.label, systemImage: mode.systemImage).tag(mode.rawValue)
            }
        }

        Divider()

        Picker("排序依据", selection: $sortFieldRaw) {
            ForEach(SandboxSortField.allCases) { field in
                Label(field.label, systemImage: field.systemImage).tag(field.rawValue)
            }
        }

        Button(
            sortAscending ? "切换为降序" : "切换为升序",
            systemImage: sortAscending ? "arrow.up" : "arrow.down"
        ) {
            sortAscending.toggle()
        }

        Toggle("文件夹优先", isOn: $foldersFirst)

        Divider()

        Toggle("显示隐藏文件", isOn: $showHiddenFiles)

        Button(
            browserVM.isFavorite(path: canonicalPath) ? "取消收藏此目录" : "收藏此目录",
            systemImage: browserVM.isFavorite(path: canonicalPath) ? "star.slash" : "star"
        ) {
            browserVM.toggleFavorite(
                path: canonicalPath,
                title: displayTitle,
                containerRoot: containerRoot,
                containerTitle: containerTitle
            )
        }

        Button("刷新", systemImage: "arrow.clockwise") {
            Task { await loadDirectory() }
        }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: SandboxItem) -> some View {
        Button("显示简介", systemImage: "info.circle") {
            detailItem = item
        }

        if item.isRegularFile {
            Button("内置查看器打开", systemImage: "eye") {
                previewItem = item
            }
            Button("系统快速查看 (QuickLook)", systemImage: "doc.viewfinder") {
                stageAndQuickLook(item)
            }
            Button("分享 / 导出到「文件」", systemImage: "square.and.arrow.up") {
                stageAndShare(item)
            }
        }

        Divider()

        Button("复制完整路径", systemImage: "doc.on.doc") {
            browserVM.copyToClipboard(item.path, toast: "已复制完整路径")
        }

        if let rel = item.relativePath, !rel.isEmpty {
            Button("复制相对路径", systemImage: "doc.on.clipboard") {
                browserVM.copyToClipboard(rel, toast: "已复制相对路径")
            }
        }

        if item.isDirectory {
            Button(
                browserVM.isFavorite(path: item.path) ? "取消收藏" : "加入个人收藏",
                systemImage: browserVM.isFavorite(path: item.path) ? "star.slash" : "star"
            ) {
                browserVM.toggleFavorite(
                    path: item.path,
                    title: item.name,
                    containerRoot: containerRoot ?? item.containerRoot,
                    containerTitle: containerTitle
                )
            }
        }

        if item.canSendToAdLock {
            Divider()
            Button("加入自定义广告列表", systemImage: "plus.circle") {
                pendingCustomTarget = item
            }
            Button("加入并立即锁死…", systemImage: "lock.shield") {
                pendingLockAndAddItem = item
            }
            Button("加入路径白名单", systemImage: "checkmark.shield") {
                vm.addWhitelistPath(item.path, note: item.name)
                browserVM.showToast("已加入路径白名单")
            }
        }
    }

    // MARK: - Actions

    private func loadDirectory() async {
        isLoading = true
        loadError = nil
        do {
            let result = try await SandboxFileService.shared.listDirectory(
                provider: vm.provider,
                path: canonicalPath,
                containerRoot: containerRoot
            )
            snapshot = result
            isLoading = false
        } catch {
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    private func handleItemTap(_ item: SandboxItem) {
        if item.isRegularFile {
            if item.isVideoFile || item.isAudioFile || item.isPDFFile {
                stageAndQuickLook(item)
            } else {
                previewItem = item
            }
        } else {
            detailItem = item
        }
    }

    private func stageAndQuickLook(_ item: SandboxItem) {
        guard !isStagingExternal else { return }
        isStagingExternal = true
        Task {
            do {
                let staged = try await SandboxFileService.shared.stageCopyForExternalUse(
                    provider: vm.provider,
                    item: item
                )
                isStagingExternal = false
                stagedQuickLookURL = StagedFileURL(url: staged)
            } catch {
                isStagingExternal = false
                actionError = error.localizedDescription
            }
        }
    }

    private func stageAndShare(_ item: SandboxItem) {
        guard !isStagingExternal else { return }
        isStagingExternal = true
        Task {
            do {
                let staged = try await SandboxFileService.shared.stageCopyForExternalUse(
                    provider: vm.provider,
                    item: item
                )
                isStagingExternal = false
                stagedShareURL = StagedFileURL(url: staged)
            } catch {
                isStagingExternal = false
                actionError = error.localizedDescription
            }
        }
    }

    // MARK: - Sticky AdLock action bar for selectable container directories

    private var currentDirectoryAdLockBar: some View {
        let alreadyCustom = vm.isCustomPath(canonicalPath)
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    if currentDirIsLocked {
                        Label("当前目录已锁死", systemImage: "lock.shield.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                    } else if alreadyCustom {
                        Label("已加入自定义广告目录", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.blue)
                    } else {
                        Label("可设为广告锁死目录", systemImage: "scope")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                    }
                    Text(relativeToContainer ?? displayTitle)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                if currentDirIsLocked {
                    Button {
                        confirmRestoreCurrentDir = true
                    } label: {
                        Label("恢复读写", systemImage: "lock.open.fill")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(.green)
                    .disabled(vm.isBusy || !vm.carrierReady)
                } else {
                    if !alreadyCustom {
                        Button("设为广告目录") {
                            addCurrentDirectoryOnly()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(vm.isBusy || !vm.carrierReady)
                    }
                    Button {
                        confirmLockCurrentDir = true
                    } label: {
                        Label("锁死此目录", systemImage: "lock.fill")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(.orange)
                    .disabled(vm.isBusy || !vm.carrierReady)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private func addToCustomAdLock(_ item: SandboxItem, lockImmediately: Bool) {
        pendingCustomTarget = nil
        pendingLockAndAddItem = nil
        let note = containerTitle.map { "\($0) · \(item.name)" } ?? item.name
        vm.addCustomPath(rawPath: item.path, note: note, lockImmediately: lockImmediately) { err in
            if let err {
                actionError = err
            } else {
                browserVM.showToast(lockImmediately ? "已加入并锁死目标" : "已加入自定义广告列表")
                Task { await loadDirectory() }
            }
        }
    }

    private func addCurrentDirectoryOnly() {
        let note = containerTitle.map { "\($0) · \(displayTitle)" } ?? displayTitle
        vm.addCustomPath(rawPath: canonicalPath, note: note, lockImmediately: false) { err in
            if let err {
                actionError = err
            } else {
                browserVM.showToast("已将当前目录加入自定义列表")
            }
        }
    }

    private func lockCurrentDirectory() {
        let note = containerTitle.map { "\($0) · \(displayTitle)" } ?? displayTitle
        vm.addCustomPath(rawPath: canonicalPath, note: note, lockImmediately: true) { err in
            if let err {
                actionError = err
            } else {
                browserVM.showToast("当前目录已清空并锁死 0555")
                Task { await loadDirectory() }
            }
        }
    }

    private func restoreCurrentDirectory() {
        let note = containerTitle.map { "\($0) · \(displayTitle)" } ?? displayTitle
        vm.setPathLocked(rawPath: canonicalPath, note: note, locked: false) { result in
            if result.success {
                browserVM.showToast("已恢复 0755 读写权限")
                Task { await loadDirectory() }
            } else {
                actionError = result.message
            }
        }
    }
}

// MARK: - Breadcrumb bar

struct SandboxBreadcrumbBar: View {
    let breadcrumbs: [SandboxBreadcrumb]
    let currentPath: String
    let onSelect: (SandboxBreadcrumb) -> Void
    let onCopyPath: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(breadcrumbs.enumerated()), id: \.element.id) { index, crumb in
                            if index > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            let isCurrent = index == breadcrumbs.count - 1
                            Button {
                                onSelect(crumb)
                            } label: {
                                Text(crumb.title)
                                    .font(.caption.weight(isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? .primary : .secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(
                                        isCurrent ? Color.secondary.opacity(0.14) : Color.clear,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .id(crumb.id)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .onAppear {
                    if let last = breadcrumbs.last {
                        proxy.scrollTo(last.id, anchor: .trailing)
                    }
                }
                .onChange(of: currentPath) { _, _ in
                    if let last = breadcrumbs.last {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(last.id, anchor: .trailing)
                        }
                    }
                }
            }

            Divider()
                .frame(height: 22)

            Button("复制当前路径", systemImage: "doc.on.doc") {
                onCopyPath()
            }
            .labelStyle(.iconOnly)
            .font(.subheadline)
            .foregroundStyle(.orange)
            .frame(minWidth: 44, minHeight: 38)
            .accessibilityHint("复制路径 \(currentPath)")
        }
        .background(.bar)
    }
}

// MARK: - List row & Grid cell

struct SandboxItemRowContent: View {
    let item: SandboxItem

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    private var subtitleText: String {
        var parts: [String] = []
        if let date = item.modifiedAt {
            parts.append(Self.dateFormatter.string(from: date))
        }
        if item.isRegularFile {
            parts.append(item.formattedSize)
        } else if item.isSymlink, let target = item.symlinkTarget {
            parts.append("→ \(target)")
        }
        parts.append(item.octalModeText)
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 26))
                    .foregroundStyle(item.symbolColor)
                    .frame(width: 34, height: 34)
                    .opacity(item.isHidden || !item.isReadable ? 0.55 : 1.0)
                    .accessibilityHidden(true)

                if !item.isReadable {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Color.secondary, in: Circle())
                        .offset(x: 3, y: 3)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.body)
                        .foregroundStyle(item.isReadable ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if item.hasAdSentinel {
                        Text("已锁")
                            .font(.caption.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(.green)
                    } else if item.isReadOnly && item.isReadable {
                        Text("只读")
                            .font(.caption.bold())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }

                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 3)
    }
}

struct SandboxItemGridCellView: View {
    let item: SandboxItem
    let provider: HotdogAccessProvider

    @State private var thumbnailImage: UIImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumbnailImage {
                        Image(uiImage: thumbnailImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(.quaternary, lineWidth: 0.5)
                            )
                    } else {
                        Image(systemName: item.symbolName)
                            .font(.system(size: 46))
                            .foregroundStyle(item.symbolColor)
                            .frame(width: 68, height: 68)
                            .opacity(item.isHidden || !item.isReadable ? 0.55 : 1.0)
                    }
                }

                if item.hasAdSentinel {
                    Image(systemName: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(Color.green, in: Circle())
                        .offset(x: 4, y: -4)
                } else if !item.isReadable {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(Color.secondary, in: Circle())
                        .offset(x: 4, y: -4)
                }
            }
            .accessibilityHidden(true)

            Text(item.name)
                .font(.caption)
                .foregroundStyle(item.isReadable ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)

            Text(item.isRegularFile ? item.formattedSize : item.octalModeText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .task(id: item.path) {
            guard item.isImageFile, thumbnailImage == nil else { return }
            if let data = await SandboxFileService.shared.loadThumbnailData(provider: provider, item: item),
               let img = UIImage(data: data) {
                thumbnailImage = img
            }
        }
    }
}

struct StagedFileURL: Identifiable {
    let id = UUID()
    let url: URL
}
