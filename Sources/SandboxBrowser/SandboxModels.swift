// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Sandbox file browser data models.
//
// Original implementation for AdLock. Deployment target iOS 17.0.

import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Navigation routes

enum SandboxRoute: Hashable {
    case appContainers
    case appGroupContainers
    case directory(path: String, title: String, containerRoot: String?, containerTitle: String?)
}

// MARK: - View & sort options

enum SandboxViewMode: String, CaseIterable, Identifiable {
    case list
    case grid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .list: return "列表"
        case .grid: return "图标"
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

enum SandboxSortField: String, CaseIterable, Identifiable {
    case name
    case date
    case size
    case kind

    var id: String { rawValue }

    var label: String {
        switch self {
        case .name: return "名称"
        case .date: return "修改日期"
        case .size: return "大小"
        case .kind: return "种类"
        }
    }

    var systemImage: String {
        switch self {
        case .name: return "textformat.abc"
        case .date: return "clock"
        case .size: return "externaldrive"
        case .kind: return "square.grid.2x2"
        }
    }
}

// MARK: - File item model

enum SandboxItemKind: String, Sendable, Hashable {
    case directory
    case regularFile
    case symlink
    case other

    var localizedLabel: String {
        switch self {
        case .directory: return "文件夹"
        case .regularFile: return "文件"
        case .symlink: return "替身 / 符号链接"
        case .other: return "特殊文件"
        }
    }
}

struct SandboxItem: Identifiable, Sendable, Hashable {
    var id: String { path }

    /// Canonical `/private/var/...` (or simulator sandbox) path.
    let path: String
    let name: String
    /// Container root if this item lives inside an App/AppGroup container.
    let containerRoot: String?
    /// Path relative to `containerRoot` when inside a container.
    let relativePath: String?
    let kind: SandboxItemKind
    let sizeBytes: Int64
    let allocatedBytes: Int64
    let modifiedAt: Date?
    let createdAt: Date?
    /// POSIX permission bits (0o777 mask).
    let posixMode: Int
    let ownerUID: UInt32
    let ownerGID: UInt32
    let inode: UInt64
    let isReadable: Bool
    let hasAdSentinel: Bool
    let symlinkTarget: String?

    var isDirectory: Bool { kind == .directory }
    var isRegularFile: Bool { kind == .regularFile }
    var isSymlink: Bool { kind == .symlink }
    var isHidden: Bool { name.hasPrefix(".") }
    var isReadOnly: Bool { (posixMode & 0o222) == 0 }
    var isLockedByAdLock: Bool {
        if isDirectory { return isReadOnly && hasAdSentinel }
        return isReadOnly
    }
    var fileExtension: String { (name as NSString).pathExtension.lowercased() }
    var octalModeText: String { String(format: "%04o", posixMode) }

    var symbolicModeText: String {
        let prefix: String
        switch kind {
        case .directory: prefix = "d"
        case .symlink: prefix = "l"
        case .regularFile: prefix = "-"
        case .other: prefix = "?"
        }
        let bits = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        let rwx = bits.map { (posixMode & $0.0) != 0 ? $0.1 : "-" }.joined()
        return prefix + rwx
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var contentType: UTType? {
        if isDirectory { return .folder }
        if isSymlink { return .symbolicLink }
        guard !fileExtension.isEmpty else { return nil }
        return UTType(filenameExtension: fileExtension)
    }

    var kindDescription: String {
        if isDirectory {
            return hasAdSentinel ? "已锁定广告目录" : "文件夹"
        }
        if isSymlink { return "符号链接" }
        if kind == .other { return "特殊文件" }
        switch fileExtension {
        case "plist": return "属性列表 (Plist)"
        case "json": return "JSON 配置"
        case "sqlite", "sqlite3", "db", "sqlitedb": return "SQLite 数据库"
        case "sqlite-wal", "db-wal", "wal": return "SQLite WAL 日志"
        case "sqlite-shm", "db-shm", "shm": return "SQLite 共享内存"
        case "xml", "html", "htm": return "XML / 网页"
        case "log", "txt", "md", "csv", "ini", "conf", "cfg": return "文本文档"
        case "zip", "gz", "tar", "bz2", "xz", "7z", "ipa": return "归档压缩包"
        case "png", "jpg", "jpeg", "webp", "heic", "gif", "bmp", "svg", "ico": return "图像"
        case "mp4", "mov", "m4v", "avi", "mkv", "webm": return "视频"
        case "mp3", "m4a", "aac", "wav", "flac", "caf", "ogg": return "音频"
        case "pdf": return "PDF 文稿"
        case "dylib", "so", "framework": return "动态库"
        default:
            if let desc = contentType?.localizedDescription, !desc.isEmpty {
                return desc
            }
            return fileExtension.isEmpty ? "文稿" : "\(fileExtension.uppercased()) 文件"
        }
    }

    var isImageFile: Bool {
        guard isRegularFile else { return false }
        if ["png", "jpg", "jpeg", "webp", "heic", "heif", "gif", "bmp", "tif", "tiff"].contains(fileExtension) {
            return true
        }
        return contentType?.conforms(to: .image) == true
    }

    var isVideoFile: Bool {
        guard isRegularFile else { return false }
        if ["mp4", "mov", "m4v", "webm", "avi", "mkv"].contains(fileExtension) {
            return true
        }
        return contentType?.conforms(to: .movie) == true || contentType?.conforms(to: .video) == true
    }

    var isAudioFile: Bool {
        guard isRegularFile else { return false }
        if ["mp3", "m4a", "aac", "wav", "flac", "caf", "ogg"].contains(fileExtension) {
            return true
        }
        return contentType?.conforms(to: .audio) == true
    }

    var isPlistFile: Bool {
        isRegularFile && (fileExtension == "plist" || name.hasSuffix(".strings"))
    }

    var isJSONFile: Bool {
        isRegularFile && fileExtension == "json"
    }

    var isSQLiteFile: Bool {
        isRegularFile && ["sqlite", "sqlite3", "db", "sqlitedb"].contains(fileExtension)
    }

    var isArchiveFile: Bool {
        isRegularFile && ["zip", "gz", "tar", "bz2", "xz", "7z", "ipa"].contains(fileExtension)
    }

    var isPDFFile: Bool {
        isRegularFile && fileExtension == "pdf"
    }

    var isTextLikeFile: Bool {
        guard isRegularFile else { return false }
        let knownText: Set<String> = [
            "txt", "log", "md", "markdown", "json", "xml", "html", "htm", "css", "js",
            "ts", "swift", "m", "h", "c", "cpp", "py", "sh", "yaml", "yml", "toml",
            "ini", "conf", "cfg", "csv", "tsv", "sql", "strings", "pbxproj", "sgmodule",
            "entitlements", "xcconfig", "url", "list"
        ]
        if knownText.contains(fileExtension) { return true }
        if contentType?.conforms(to: .text) == true { return true }
        return false
    }

    var symbolName: String {
        if isDirectory {
            if hasAdSentinel || isReadOnly { return "folder.fill.badge.minus" }
            return "folder.fill"
        }
        if isSymlink { return "link.circle.fill" }
        if kind == .other { return "questionmark.square.dashed" }
        if isImageFile { return "photo.fill" }
        if isVideoFile { return "film.fill" }
        if isAudioFile { return "waveform.circle.fill" }
        if isPDFFile { return "doc.richtext.fill" }
        if isPlistFile || isJSONFile || fileExtension == "xml" { return "curlybraces.square.fill" }
        if isSQLiteFile { return "cylinder.split.1x2.fill" }
        if isArchiveFile { return "doc.zipper" }
        if isTextLikeFile { return "doc.text.fill" }
        return "doc.fill"
    }

    var symbolColor: Color {
        if isDirectory {
            if hasAdSentinel { return .green }
            if isReadOnly { return .orange }
            return .blue
        }
        if isSymlink { return .cyan }
        if isImageFile { return .purple }
        if isVideoFile { return .pink }
        if isAudioFile { return .red }
        if isPDFFile { return .red }
        if isPlistFile || isJSONFile || fileExtension == "xml" { return .indigo }
        if isSQLiteFile { return .teal }
        if isArchiveFile { return .brown }
        if isTextLikeFile { return .secondary }
        return .gray
    }

    /// True when the item lies inside an App/AppGroup container (not the root itself)
    /// and passes AdLock's static safety validation for locking/whitelisting.
    var canSendToAdLock: Bool {
        (try? AdLockEngine.validateTargetPath(path, knownIdentifier: nil)) != nil
    }
}

// MARK: - Directory listing result & metadata

struct SandboxDirectorySnapshot: Sendable {
    let path: String
    let items: [SandboxItem]
    let totalEntriesOnDisk: Int
    let isTruncated: Bool
    let modifiedAt: Date?
    let posixMode: Int?
    let hasSentinel: Bool

    var folderCount: Int { items.filter(\.isDirectory).count }
    var fileCount: Int { items.filter { !$0.isDirectory }.count }
    var directFileBytes: Int64 { items.filter(\.isRegularFile).reduce(0) { $0 + $1.sizeBytes } }
}

// MARK: - Favorites & Recents

struct SandboxFavorite: Codable, Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    let title: String
    let containerRoot: String?
    let containerTitle: String?
    let addedAt: Date
}

// MARK: - File preview payload

enum SandboxPreviewKind: Sendable {
    case image(Data)
    case plist(formatted: String, formatLabel: String)
    case json(formatted: String)
    case text(content: String, encodingName: String)
    case binary
}

struct SandboxPreviewPayload: Sendable {
    let item: SandboxItem
    let kind: SandboxPreviewKind
    let rawPrefix: Data
    let totalBytes: Int64
    let isTruncated: Bool
    let textFallback: String?
    let hexDump: String
}

// MARK: - Breadcrumb segment

struct SandboxBreadcrumb: Identifiable, Hashable {
    var id: String { path }
    let title: String
    let path: String
    let containerRoot: String?
    let containerTitle: String?
}
