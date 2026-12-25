// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Multi-mode sandbox file viewer, QuickLook & Share sheets.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import QuickLook
import SwiftUI
import UIKit

enum SandboxViewerDisplayMode: String, CaseIterable, Identifiable {
    case auto = "智能"
    case text = "文本"
    case hex = "十六进制"

    var id: String { rawValue }
}

struct SandboxFileViewerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let item: SandboxItem
    let provider: HotdogAccessProvider
    @ObservedObject var browserVM: SandboxBrowserViewModel

    @State private var payload: SandboxPreviewPayload?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var displayMode: SandboxViewerDisplayMode = .auto
    @State private var wrapLines = true
    @State private var searchText = ""

    @State private var isStaging = false
    @State private var stagedQuickLook: StagedFileURL?
    @State private var stagedShare: StagedFileURL?
    @State private var actionError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if payload != nil {
                    modePickerBar
                    Divider()
                }
                viewerBody
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("快速查看", systemImage: "doc.viewfinder") {
                        openQuickLook()
                    }
                    .disabled(isStaging)

                    Menu("更多", systemImage: "ellipsis.circle") {
                        Button("分享 / 导出", systemImage: "square.and.arrow.up") {
                            openShare()
                        }
                        if let copyable = currentTextForCopy {
                            Button("复制当前文本", systemImage: "doc.on.doc") {
                                browserVM.copyToClipboard(copyable, toast: "已复制文件内容")
                            }
                        }
                        Button("复制文件路径", systemImage: "link") {
                            browserVM.copyToClipboard(item.path, toast: "已复制文件路径")
                        }
                        Divider()
                        Toggle("自动换行", isOn: $wrapLines)
                    }
                }
            }
            .task(id: item.path) {
                await loadFile()
            }
            .sheet(item: $stagedQuickLook) { staged in
                SandboxQuickLookSheet(fileURL: staged.url) {
                    SandboxFileService.removeStagedCopy(at: staged.url)
                }
            }
            .sheet(item: $stagedShare) { staged in
                SandboxActivitySheet(fileURL: staged.url) {
                    SandboxFileService.removeStagedCopy(at: staged.url)
                }
            }
            .alert("操作失败", isPresented: Binding(
                get: { actionError != nil },
                set: { if !$0 { actionError = nil } }
            )) {
                Button("好", role: .cancel) { actionError = nil }
            } message: {
                Text(actionError ?? "")
            }
        }
    }

    private var modePickerBar: some View {
        HStack(spacing: 10) {
            Picker("查看模式", selection: $displayMode) {
                ForEach(SandboxViewerDisplayMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var viewerBody: some View {
        if isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在读取文件…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let loadError {
            ContentUnavailableView {
                Label("无法预览此文件", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("尝试系统快速查看", systemImage: "doc.viewfinder") {
                    openQuickLook()
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let payload {
            switch displayMode {
            case .auto:
                autoView(for: payload)
            case .text:
                if let text = payload.textFallback {
                    monospaceTextView(
                        text: text,
                        headerBadge: "纯文本 · \(item.formattedSize)",
                        isTruncated: payload.isTruncated,
                        totalBytes: payload.totalBytes
                    )
                } else {
                    ContentUnavailableView(
                        "无法解码为文本",
                        systemImage: "doc.questionmark",
                        description: Text("请切换至「十六进制」或使用右上角「快速查看」。")
                    )
                }
            case .hex:
                monospaceTextView(
                    text: payload.hexDump,
                    headerBadge: "十六进制 (Hex) · \(item.formattedSize)",
                    isTruncated: payload.totalBytes > Int64(payload.rawPrefix.count),
                    totalBytes: payload.totalBytes,
                    forceNoWrap: true
                )
            }
        }
    }

    @ViewBuilder
    private func autoView(for payload: SandboxPreviewPayload) -> some View {
        switch payload.kind {
        case .image(let data):
            if let image = UIImage(data: data) {
                SandboxZoomableImageView(image: image, fileSize: item.formattedSize)
            } else {
                monospaceTextView(
                    text: payload.hexDump,
                    headerBadge: "无法解码图像，已回退 Hex",
                    isTruncated: payload.isTruncated,
                    totalBytes: payload.totalBytes,
                    forceNoWrap: true
                )
            }
        case .plist(let formatted, let formatLabel):
            monospaceTextView(
                text: formatted,
                headerBadge: "\(formatLabel) · \(item.formattedSize)",
                isTruncated: payload.isTruncated,
                totalBytes: payload.totalBytes
            )
        case .json(let formatted):
            monospaceTextView(
                text: formatted,
                headerBadge: "格式化 JSON · \(item.formattedSize)",
                isTruncated: payload.isTruncated,
                totalBytes: payload.totalBytes
            )
        case .text(let content, let encodingName):
            monospaceTextView(
                text: content,
                headerBadge: "\(encodingName) 文本 · \(item.formattedSize)",
                isTruncated: payload.isTruncated,
                totalBytes: payload.totalBytes
            )
        case .binary:
            monospaceTextView(
                text: payload.hexDump,
                headerBadge: "二进制文件 · \(item.formattedSize)（可点右上角快速查看）",
                isTruncated: payload.isTruncated,
                totalBytes: payload.totalBytes,
                forceNoWrap: true
            )
        }
    }

    @ViewBuilder
    private func monospaceTextView(
        text: String,
        headerBadge: String,
        isTruncated: Bool,
        totalBytes: Int64,
        forceNoWrap: Bool = false
    ) -> some View {
        let filteredText = filterLinesIfNeeded(text)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(headerBadge)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if isTruncated {
                    Text("已截断（总计 \(ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file))）")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.08))

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("在文件内容中过滤关键词…", text: $searchText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .font(.subheadline)
                if !searchText.isEmpty {
                    Button("清除", systemImage: "xmark.circle.fill") {
                        searchText = ""
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Divider()

            if wrapLines && !forceNoWrap {
                ScrollView(.vertical) {
                    Text(filteredText)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
            } else {
                ScrollView([.horizontal, .vertical]) {
                    Text(filteredText)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(14)
                }
            }
        }
    }

    private func filterLinesIfNeeded(_ text: String) -> String {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return text }
        let matched = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
            .compactMap { idx, line -> String? in
                guard line.localizedCaseInsensitiveContains(query) else { return nil }
                return "\(idx + 1): \(line)"
            }
        if matched.isEmpty {
            return "（未找到包含「\(query)」的行）"
        }
        return matched.joined(separator: "\n")
    }

    private var currentTextForCopy: String? {
        guard let payload else { return nil }
        switch displayMode {
        case .hex:
            return payload.hexDump
        case .text:
            return payload.textFallback
        case .auto:
            switch payload.kind {
            case .plist(let formatted, _), .json(let formatted), .text(let formatted, _):
                return formatted
            case .binary:
                return payload.hexDump
            case .image:
                return nil
            }
        }
    }

    private func loadFile() async {
        isLoading = true
        loadError = nil
        do {
            payload = try await SandboxFileService.shared.loadPreview(provider: provider, item: item)
            isLoading = false
        } catch {
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    private func openQuickLook() {
        guard !isStaging else { return }
        isStaging = true
        Task {
            do {
                let staged = try await SandboxFileService.shared.stageCopyForExternalUse(
                    provider: provider,
                    item: item
                )
                isStaging = false
                stagedQuickLook = StagedFileURL(url: staged)
            } catch {
                isStaging = false
                actionError = error.localizedDescription
            }
        }
    }

    private func openShare() {
        guard !isStaging else { return }
        isStaging = true
        Task {
            do {
                let staged = try await SandboxFileService.shared.stageCopyForExternalUse(
                    provider: provider,
                    item: item
                )
                isStaging = false
                stagedShare = StagedFileURL(url: staged)
            } catch {
                isStaging = false
                actionError = error.localizedDescription
            }
        }
    }
}

// MARK: - Zoomable image view

private struct SandboxZoomableImageView: View {
    let image: UIImage
    let fileSize: String

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(Int(image.size.width * image.scale)) × \(Int(image.size.height * image.scale)) px · \(fileSize)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if scale > 1.01 {
                    Button("重置缩放") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            scale = 1.0
                            lastScale = 1.0
                        }
                    }
                    .font(.caption)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.08))

            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                scale = max(1.0, min(6.0, lastScale * value))
                            }
                            .onEnded { _ in
                                lastScale = scale
                            }
                    )
                    .padding()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
        }
    }
}

// MARK: - Native QuickLook wrapper

struct SandboxQuickLookSheet: UIViewControllerRepresentable {
    let fileURL: URL
    let onCleanup: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL, onCleanup: onCleanup)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.delegate = context.coordinator
        let nav = UINavigationController(rootViewController: controller)
        controller.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: context.coordinator,
            action: #selector(Coordinator.dismissTapped(_:))
        )
        context.coordinator.hostNav = nav
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        let fileURL: URL
        let onCleanup: () -> Void
        weak var hostNav: UINavigationController?

        init(fileURL: URL, onCleanup: @escaping () -> Void) {
            self.fileURL = fileURL
            self.onCleanup = onCleanup
        }

        deinit {
            onCleanup()
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileURL as NSURL
        }

        func previewControllerDidDismiss(_ controller: QLPreviewController) {
            onCleanup()
        }

        @objc func dismissTapped(_ sender: Any) {
            hostNav?.dismiss(animated: true) { [onCleanup] in
                onCleanup()
            }
        }
    }
}

// MARK: - Native Share Sheet wrapper

struct SandboxActivitySheet: UIViewControllerRepresentable {
    let fileURL: URL
    let onCleanup: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in
            onCleanup()
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
