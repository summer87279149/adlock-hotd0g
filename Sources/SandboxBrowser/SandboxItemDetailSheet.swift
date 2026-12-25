// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Apple Files-style "Get Info" inspector sheet.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import SwiftUI

struct SandboxItemDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var vm: AdLockViewModel

    let item: SandboxItem
    @ObservedObject var browserVM: SandboxBrowserViewModel
    let onPreview: () -> Void
    let onQuickLook: () -> Void
    let onShare: () -> Void
    let onAddToCustomAdLock: () -> Void
    let onAddAndLockImmediately: () -> Void

    @State private var computedFolderSize: Int64?
    @State private var isComputingSize = false

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                heroSection
                pathSection
                metadataSection
                actionsSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("简介")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .bold()
                }
            }
        }
    }

    private var heroSection: some View {
        Section {
            HStack(spacing: 16) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 44))
                    .foregroundStyle(item.symbolColor)
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.headline)
                        .textSelection(.enabled)
                    Text(item.kindDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if item.hasAdSentinel {
                        Label("已锁定防重建 (.erosion_adlock)", systemImage: "lock.shield.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                    } else if item.isReadOnly {
                        Label("只读权限 (\(item.octalModeText))", systemImage: "lock.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var pathSection: some View {
        Section("路径信息") {
            VStack(alignment: .leading, spacing: 6) {
                Text("完整沙盒路径")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(item.path)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)

            Button("复制完整路径", systemImage: "doc.on.doc") {
                browserVM.copyToClipboard(item.path, toast: "已复制完整路径")
            }

            if let rel = item.relativePath, !rel.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("容器内相对路径")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(rel)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)

                Button("复制相对路径", systemImage: "doc.on.clipboard") {
                    browserVM.copyToClipboard(rel, toast: "已复制相对路径")
                }
            }

            if let target = item.symlinkTarget {
                VStack(alignment: .leading, spacing: 4) {
                    Text("符号链接指向")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(target)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(.cyan)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var metadataSection: some View {
        Section("通用信息") {
            if item.isDirectory {
                HStack {
                    Text("文件夹大小")
                    Spacer()
                    if let computedFolderSize {
                        Text(ByteCountFormatter.string(fromByteCount: computedFolderSize, countStyle: .file))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else if isComputingSize {
                        ProgressView()
                    } else {
                        Button("计算大小") {
                            computeSize()
                        }
                    }
                }
            } else {
                LabeledContent("大小", value: "\(item.formattedSize)（\(item.sizeBytes) 字节）")
                if item.allocatedBytes > 0 {
                    LabeledContent(
                        "磁盘占用",
                        value: ByteCountFormatter.string(fromByteCount: item.allocatedBytes, countStyle: .file)
                    )
                }
            }

            LabeledContent("POSIX 权限", value: "\(item.octalModeText)  \(item.symbolicModeText)")
            LabeledContent("所有者 (UID / GID)", value: "\(item.ownerUID) / \(item.ownerGID)")
            LabeledContent("Inode", value: "\(item.inode)")

            if let created = item.createdAt {
                LabeledContent("创建时间", value: Self.dateFormatter.string(from: created))
            }
            if let modified = item.modifiedAt {
                LabeledContent("修改时间", value: Self.dateFormatter.string(from: modified))
            }
        }
    }

    private var actionsSection: some View {
        Section("操作") {
            if item.isRegularFile {
                Button("内置查看器预览", systemImage: "eye", action: onPreview)
                Button("系统快速查看 (QuickLook)", systemImage: "doc.viewfinder", action: onQuickLook)
                Button("分享 / 导出到「文件」", systemImage: "square.and.arrow.up", action: onShare)
            }

            if item.isDirectory {
                Button(
                    browserVM.isFavorite(path: item.path) ? "取消个人收藏" : "加入个人收藏",
                    systemImage: browserVM.isFavorite(path: item.path) ? "star.slash" : "star"
                ) {
                    browserVM.toggleFavorite(
                        path: item.path,
                        title: item.name,
                        containerRoot: item.containerRoot,
                        containerTitle: nil
                    )
                }
            }

            if item.canSendToAdLock {
                Button("加入自定义广告列表", systemImage: "plus.circle", action: onAddToCustomAdLock)
                Button("加入并立即锁死…", systemImage: "lock.shield", action: onAddAndLockImmediately)
                Button("加入路径白名单", systemImage: "checkmark.shield") {
                    vm.addWhitelistPath(item.path, note: item.name)
                    browserVM.showToast("已加入路径白名单")
                    dismiss()
                }
            } else if !SandboxFileService.isInsideOwnSandbox(item.path),
                      let reason = AdLockEngine.customTargetRestrictionReason(forPath: item.path) {
                Label("不可设为广告目标：\(reason)", systemImage: "shield.lefthalf.filled")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func computeSize() {
        isComputingSize = true
        Task {
            let size = try? await SandboxFileService.shared.computeDirectorySize(
                provider: vm.provider,
                path: item.path,
                containerRoot: item.containerRoot
            )
            computedFolderSize = size
            isComputingSize = false
        }
    }
}
