// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Searchable & sortable container directory view.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import SwiftUI

struct SandboxContainerListView: View {
    @EnvironmentObject private var vm: AdLockViewModel
    @ObservedObject var browserVM: SandboxBrowserViewModel
    let isAppGroup: Bool

    @State private var searchText = ""
    @State private var sortByIdentifier = false

    private var baseContainers: [ContainerInfo] {
        isAppGroup ? browserVM.appGroupContainers : browserVM.appContainers
    }

    private var adEntryMap: [String: AdContainerEntry] {
        Dictionary(uniqueKeysWithValues: vm.entries.map { ($0.container.rootPath, $0) })
    }

    private var displayedContainers: [ContainerInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var filtered = baseContainers
        if !query.isEmpty {
            filtered = filtered.filter { container in
                browserVM.friendlyTitle(for: container).localizedCaseInsensitiveContains(query)
                    || (container.identifier ?? "").localizedCaseInsensitiveContains(query)
                    || container.rootPath.localizedCaseInsensitiveContains(query)
            }
        }
        return filtered.sorted { lhs, rhs in
            if lhs.isUnknown != rhs.isUnknown { return !lhs.isUnknown }
            if sortByIdentifier {
                let left = lhs.identifier ?? lhs.rootPath
                let right = rhs.identifier ?? rhs.rootPath
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }
            return browserVM.friendlyTitle(for: lhs)
                .localizedCaseInsensitiveCompare(browserVM.friendlyTitle(for: rhs)) == .orderedAscending
        }
    }

    private var rootParentPath: String {
        isAppGroup ? AdRules.appGroupContainersRoot : AdRules.appContainersRoot
    }

    var body: some View {
        List {
            if browserVM.isLoadingContainers && baseContainers.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在枚举容器…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if displayedContainers.isEmpty {
                Section {
                    if !searchText.isEmpty {
                        ContentUnavailableView.search
                    } else {
                        ContentUnavailableView(
                            isAppGroup ? "暂无共享容器" : "暂无应用容器",
                            systemImage: isAppGroup ? "square.stack.3d.up" : "app.dashed",
                            description: Text("请下拉刷新或检查 carrier 状态。")
                        )
                    }
                }
            } else {
                Section {
                    ForEach(displayedContainers) { container in
                        let title = browserVM.friendlyTitle(for: container)
                        NavigationLink(value: SandboxRoute.directory(
                            path: container.rootPath,
                            title: title,
                            containerRoot: container.rootPath,
                            containerTitle: title
                        )) {
                            SandboxContainerRowContent(
                                container: container,
                                title: title,
                                subtitle: browserVM.subtitle(for: container),
                                adEntry: adEntryMap[container.rootPath],
                                isFavorite: browserVM.isFavorite(path: container.rootPath)
                            )
                        }
                        .contextMenu {
                            Button("复制容器路径", systemImage: "doc.on.doc") {
                                browserVM.copyToClipboard(container.rootPath, toast: "已复制容器路径")
                            }
                            if let id = container.identifier {
                                Button("复制标识", systemImage: "tag") {
                                    browserVM.copyToClipboard(id, toast: "已复制标识")
                                }
                            }
                            Button(
                                browserVM.isFavorite(path: container.rootPath) ? "取消收藏" : "加入收藏",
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
                } footer: {
                    Text("共 \(displayedContainers.count) 个容器 · 父路径 \(rootParentPath)")
                        .font(.caption)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(isAppGroup ? "共享容器" : "应用沙盒")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: isAppGroup ? "搜索 AppGroup 名称或 ID" : "搜索应用名称、Bundle ID 或 UUID")
        .refreshable {
            browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
        }
        .toolbar {
            ToolbarTitleMenu {
                Button("复制父目录路径", systemImage: "doc.on.doc") {
                    browserVM.copyToClipboard(rootParentPath, toast: "已复制父目录路径")
                }
                NavigationLink(value: SandboxRoute.directory(
                    path: rootParentPath,
                    title: isAppGroup ? "AppGroup 原始目录" : "Application 原始目录",
                    containerRoot: nil,
                    containerTitle: nil
                )) {
                    Label("以原始 UUID 列表打开", systemImage: "folder")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu("排序与显示", systemImage: "ellipsis.circle") {
                    Picker("排序方式", selection: $sortByIdentifier) {
                        Label("按应用名称", systemImage: "textformat.abc").tag(false)
                        Label("按 Bundle ID", systemImage: "tag").tag(true)
                    }
                    Divider()
                    Toggle(
                        "显示系统容器（只读）",
                        isOn: Binding(
                            get: { browserVM.includeSystemContainers },
                            set: { browserVM.setIncludeSystemContainers($0, provider: vm.provider, logStore: vm.logStore) }
                        )
                    )
                    Button("刷新列表", systemImage: "arrow.clockwise") {
                        browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore, force: true)
                    }
                }
            }
        }
        .onAppear {
            if !browserVM.hasLoadedContainers && vm.carrierReady {
                browserVM.loadContainers(provider: vm.provider, logStore: vm.logStore)
            }
        }
    }
}
