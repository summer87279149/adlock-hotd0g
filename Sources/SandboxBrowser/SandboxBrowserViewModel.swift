// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Sandbox browser view model & state store.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import Foundation
import SwiftUI
import UIKit

@MainActor
final class SandboxBrowserViewModel: ObservableObject {
    private static let favoritesKey = "com.muzifafa.adlock.sandboxFavorites.v1"

    @Published var navigationPath: [SandboxRoute] = []
    @Published private(set) var containers: [ContainerInfo] = []
    @Published private(set) var isLoadingContainers = false
    @Published private(set) var hasLoadedContainers = false
    @Published var includeSystemContainers = false
    @Published private(set) var favorites: [SandboxFavorite] = []
    @Published var toastMessage: String?

    private var toastTask: Task<Void, Never>?

    init() {
        loadFavorites()
    }

    var appContainers: [ContainerInfo] {
        containers.filter { !$0.isAppGroup }
    }

    var appGroupContainers: [ContainerInfo] {
        containers.filter { $0.isAppGroup }
    }

    // MARK: - Container enumeration

    func syncFromAdScan(entries: [AdContainerEntry]) {
        guard !includeSystemContainers else { return }
        let scanned = entries.map(\.container)
        guard !scanned.isEmpty else { return }
        containers = scanned
        hasLoadedContainers = true
    }

    func loadContainers(
        provider: HotdogAccessProvider,
        logStore: LogStore,
        force: Bool = false
    ) {
        guard provider.carrierReady else { return }
        if isLoadingContainers { return }
        if hasLoadedContainers && !force { return }

        isLoadingContainers = true
        let includeSystem = includeSystemContainers
        Task {
            let discovered = await SandboxFileService.shared.enumerateContainers(
                provider: provider,
                includeSystem: includeSystem,
                log: { message in logStore.logFromAnywhere("[文件] \(message)") }
            )
            self.containers = discovered
            self.hasLoadedContainers = true
            self.isLoadingContainers = false
        }
    }

    func setIncludeSystemContainers(
        _ include: Bool,
        provider: HotdogAccessProvider,
        logStore: LogStore
    ) {
        guard includeSystemContainers != include else { return }
        includeSystemContainers = include
        loadContainers(provider: provider, logStore: logStore, force: true)
    }

    // MARK: - Navigation helpers

    func openContainer(_ container: ContainerInfo) {
        let title = friendlyTitle(for: container)
        navigationPath = [
            .directory(
                path: container.rootPath,
                title: title,
                containerRoot: container.rootPath,
                containerTitle: title
            )
        ]
    }

    /// Navigates to an arbitrary path, building intermediate folder steps inside
    /// the container so the user can tap Back through parent folders naturally.
    func openPath(
        _ rawPath: String,
        preferredTitle: String? = nil,
        containerRoot: String? = nil,
        containerTitle: String? = nil
    ) {
        let canonical = AdPath.canonical(rawPath)
        guard SandboxFileService.canBrowsePath(canonical) else {
            showToast("路径不在允许浏览范围内")
            return
        }

        let resolvedRoot: String?
        let resolvedContainerTitle: String?

        if let containerRoot {
            resolvedRoot = AdPath.canonical(containerRoot)
            resolvedContainerTitle = containerTitle
        } else if let ref = AdPath.containerRef(forPath: canonical) {
            resolvedRoot = ref.rootPath
            if let existing = containers.first(where: { $0.rootPath == ref.rootPath }) {
                resolvedContainerTitle = friendlyTitle(for: existing)
            } else {
                resolvedContainerTitle = containerTitle ?? AdPath.lastComponent(ref.rootPath)
            }
        } else if SandboxFileService.isInsideOwnSandbox(canonical) {
            resolvedRoot = SandboxFileService.ownSandboxRoot
            resolvedContainerTitle = containerTitle ?? "AdLock 沙盒"
        } else {
            resolvedRoot = nil
            resolvedContainerTitle = containerTitle
        }

        var routes: [SandboxRoute] = []
        if let root = resolvedRoot {
            let rootTitle = resolvedContainerTitle ?? AdPath.lastComponent(root)
            routes.append(
                .directory(
                    path: root,
                    title: rootTitle,
                    containerRoot: root,
                    containerTitle: rootTitle
                )
            )
            if canonical != root && canonical.hasPrefix(root + "/") {
                let rel = String(canonical.dropFirst(root.count + 1))
                let parts = rel.split(separator: "/").map(String.init)
                var cursor = root
                for (index, part) in parts.enumerated() {
                    cursor = AdPath.joining(cursor, part)
                    let stepTitle = (index == parts.count - 1) ? (preferredTitle ?? part) : part
                    routes.append(
                        .directory(
                            path: cursor,
                            title: stepTitle,
                            containerRoot: root,
                            containerTitle: rootTitle
                        )
                    )
                }
            }
        } else {
            let knownRoots: [(String, String)] = [
                ("/private/var/mobile/Media", "媒体目录"),
                ("/private/var/mobile/Library", "用户资源库"),
                (AdRules.appContainersRoot, "应用容器"),
                (AdRules.appGroupContainersRoot, "共享容器"),
                ("/private/var/mobile/Containers", "Containers")
            ]
            if let matched = knownRoots.first(where: { canonical == $0.0 || canonical.hasPrefix($0.0 + "/") }) {
                routes.append(
                    .directory(
                        path: matched.0,
                        title: matched.1,
                        containerRoot: nil,
                        containerTitle: nil
                    )
                )
                if canonical != matched.0 {
                    let rel = String(canonical.dropFirst(matched.0.count + 1))
                    let parts = rel.split(separator: "/").map(String.init)
                    var cursor = matched.0
                    for (index, part) in parts.enumerated() {
                        cursor = AdPath.joining(cursor, part)
                        let stepTitle = (index == parts.count - 1) ? (preferredTitle ?? part) : part
                        routes.append(
                            .directory(
                                path: cursor,
                                title: stepTitle,
                                containerRoot: nil,
                                containerTitle: nil
                            )
                        )
                    }
                }
            } else {
                let title = preferredTitle ?? AdPath.lastComponent(canonical)
                routes.append(
                    .directory(
                        path: canonical,
                        title: title,
                        containerRoot: nil,
                        containerTitle: nil
                    )
                )
            }
        }

        navigationPath = routes
    }

    func popToPath(_ targetPath: String) {
        let canon = AdPath.canonical(targetPath)
        if let idx = navigationPath.firstIndex(where: { route in
            if case .directory(let path, _, _, _) = route {
                return AdPath.canonical(path) == canon
            }
            return false
        }) {
            if idx + 1 < navigationPath.count {
                navigationPath = Array(navigationPath.prefix(idx + 1))
            }
        } else if SandboxFileService.canBrowsePath(canon) {
            openPath(canon)
        }
    }

    // MARK: - Display helpers

    func friendlyTitle(for container: ContainerInfo) -> String {
        if let id = container.identifier {
            let friendly = SandboxFileService.shared.friendlyAppName(
                forIdentifier: id,
                isAppGroup: container.isAppGroup
            )
            return friendly
        }
        let short = String(AdPath.lastComponent(container.rootPath).prefix(8))
        return container.isAppGroup ? "未知共享组 (\(short)…)" : "未知应用 (\(short)…)"
    }

    func subtitle(for container: ContainerInfo) -> String {
        if let id = container.identifier {
            return id
        }
        return AdPath.lastComponent(container.rootPath)
    }

    // MARK: - Favorites

    func isFavorite(path: String) -> Bool {
        let canon = AdPath.canonical(path)
        return favorites.contains { $0.path == canon }
    }

    func toggleFavorite(
        path: String,
        title: String,
        containerRoot: String?,
        containerTitle: String?
    ) {
        let canon = AdPath.canonical(path)
        if let idx = favorites.firstIndex(where: { $0.path == canon }) {
            favorites.remove(at: idx)
            persistFavorites()
            showToast("已取消收藏")
        } else {
            let fav = SandboxFavorite(
                path: canon,
                title: title,
                containerRoot: containerRoot.map(AdPath.canonical),
                containerTitle: containerTitle,
                addedAt: Date()
            )
            favorites.insert(fav, at: 0)
            persistFavorites()
            showToast("已加入个人收藏")
        }
    }

    func removeFavorite(_ fav: SandboxFavorite) {
        favorites.removeAll { $0.id == fav.id }
        persistFavorites()
    }

    private func loadFavorites() {
        guard let data = UserDefaults.standard.data(forKey: Self.favoritesKey),
              let decoded = try? JSONDecoder().decode([SandboxFavorite].self, from: data) else {
            favorites = []
            return
        }
        favorites = decoded
    }

    private func persistFavorites() {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: Self.favoritesKey)
        }
    }

    // MARK: - Clipboard & feedback

    func copyToClipboard(_ text: String, toast: String = "已复制到剪贴板") {
        UIPasteboard.general.string = text
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        showToast(toast)
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                self.toastMessage = nil
            }
        }
    }
}
