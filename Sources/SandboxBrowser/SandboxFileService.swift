// SPDX-License-Identifier: GPL-3.0-or-later
// AdLock (com.muzifafa.adlock) — Hotd0g-aware sandbox filesystem service.
//
// Design informed by WQFiles' hotd0g access & staging safeguards (GPL-3.0-or-later)
// and AdLock's HotdogAccessProvider: every external read acquires scoped grants
// off the main thread and releases them deterministically, symlinks are never
// followed when reading/copying regular files, and QuickLook / Share Sheet always
// operate on temporary copies staged inside AdLock's own tmp directory.

import Darwin
import Foundation
import ObjectiveC

enum SandboxFileError: LocalizedError {
    case carrierNotReady
    case notReadable(String)
    case notRegularFile(String)
    case fileTooLarge(String, Int64)
    case copyFailed(String)
    case unsupportedPath(String)

    var errorDescription: String? {
        switch self {
        case .carrierNotReady:
            return "carrier 未就绪，无法访问其他应用的沙盒。请先在「锁死」页或上方设置 carrier 文件夹。"
        case .notReadable(let detail):
            return "无法读取目录或文件：\(detail)"
        case .notRegularFile(let name):
            return "「\(name)」不是普通文件（符号链接或特殊文件已安全跳过）。"
        case .fileTooLarge(let name, let limit):
            let limitStr = ByteCountFormatter.string(fromByteCount: limit, countStyle: .file)
            return "「\(name)」超出安全上限（\(limitStr)），已跳过以防内存不足。"
        case .copyFailed(let detail):
            return "准备临时副本失败：\(detail)"
        case .unsupportedPath(let path):
            return "路径不在允许浏览范围内：\(path)"
        }
    }
}

/// Thread-safe filesystem & staging helper for browsing App/AppGroup sandboxes
/// and AdLock's own sandbox. All blocking POSIX / hotd0g calls run on a dedicated
/// background queue so the main actor is never blocked.
final class SandboxFileService: @unchecked Sendable {
    static let shared = SandboxFileService()

    private static let ioQueue = DispatchQueue(
        label: "com.muzifafa.adlock.sandbox.io",
        qos: .userInitiated
    )
    private static let stagingPrefix = "AdLockSandboxPreview-"
    private static let maxDirectoryEntries = 5_000
    private static let maxTextPreviewBytes = 512 * 1024        // 512 KB
    private static let maxStructuredPreviewBytes = 2 * 1024 * 1024 // 2 MB for plist/json
    private static let maxImagePreviewBytes = 20 * 1024 * 1024 // 20 MB
    private static let maxHexPreviewBytes = 64 * 1024          // 64 KB
    private static let maxStageCopyBytes: Int64 = 256 * 1024 * 1024 // 256 MB

    private let thumbnailCache = NSCache<NSString, NSData>()
    private let nameCacheLock = NSLock()
    private var lsNameCache: [String: String?] = [:]

    private init() {
        thumbnailCache.countLimit = 120
        thumbnailCache.totalCostLimit = 24 * 1024 * 1024
    }

    // MARK: - Path helpers

    static var ownSandboxRoot: String {
        AdPath.canonical(NSHomeDirectory())
    }

    static func isInsideOwnSandbox(_ rawPath: String) -> Bool {
        let canon = AdPath.canonical(rawPath)
        let own = ownSandboxRoot
        return canon == own || canon.hasPrefix(own + "/")
    }

    static func canBrowsePath(_ rawPath: String) -> Bool {
        isInsideOwnSandbox(rawPath) || adlock_path_supported(rawPath)
    }

    // MARK: - App display name enrichment

    /// Resolves a user-friendly name for a Bundle ID or AppGroup ID.
    /// Uses AdRules' built-in table first, then safely queries LaunchServices
    /// (`LSApplicationProxy`) when available, falling back to the identifier.
    func friendlyAppName(forIdentifier identifier: String, isAppGroup: Bool) -> String {
        let baseIdentifier: String
        if isAppGroup, identifier.lowercased().hasPrefix("group.") {
            baseIdentifier = String(identifier.dropFirst("group.".count))
        } else {
            baseIdentifier = identifier
        }

        if let builtIn = AdRules.displayNames[baseIdentifier.lowercased()] {
            return builtIn
        }

        if let lsName = lookupLaunchServicesName(bundleID: baseIdentifier) {
            return lsName
        }

        // Try parent bundle ID for extensions/groups like com.foo.bar.widget
        let parts = baseIdentifier.split(separator: ".")
        if parts.count >= 4 {
            let parentID = parts.dropLast().joined(separator: ".")
            if let builtIn = AdRules.displayNames[parentID.lowercased()] {
                return builtIn
            }
            if let lsName = lookupLaunchServicesName(bundleID: parentID) {
                return lsName
            }
        }

        return identifier
    }

    private func lookupLaunchServicesName(bundleID: String) -> String? {
        nameCacheLock.lock()
        if let cached = lsNameCache[bundleID] {
            nameCacheLock.unlock()
            return cached
        }
        nameCacheLock.unlock()

        var resolved: String?
        if let proxyClass = NSClassFromString("LSApplicationProxy") as? NSObject.Type {
            let factorySel = NSSelectorFromString("applicationProxyForIdentifier:")
            let nameSel = NSSelectorFromString("localizedName")
            if proxyClass.responds(to: factorySel),
               let unmanagedProxy = proxyClass.perform(factorySel, with: bundleID),
               let proxy = unmanagedProxy.takeUnretainedValue() as? NSObject,
               proxy.responds(to: nameSel),
               let unmanagedName = proxy.perform(nameSel),
               let name = unmanagedName.takeUnretainedValue() as? String {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && trimmed != bundleID {
                    resolved = trimmed
                }
            }
        }

        nameCacheLock.lock()
        lsNameCache[bundleID] = resolved
        nameCacheLock.unlock()
        return resolved
    }

    // MARK: - Scoped hotd0g access

    /// Executes `body` while holding the minimum necessary hotd0g grants.
    /// AdLock's own sandbox needs no grant and runs directly (including on Simulator).
    private func withScopedAccess<T>(
        provider: HotdogAccessProvider,
        path: String,
        containerRoot: String?,
        write: Bool = false,
        body: (String) throws -> T
    ) throws -> T {
        let canonical = AdPath.canonical(path)
        if Self.isInsideOwnSandbox(canonical) {
            return try body(canonical)
        }
        guard adlock_path_supported(canonical) else {
            throw SandboxFileError.unsupportedPath(canonical)
        }
        guard provider.carrierReady else {
            throw SandboxFileError.carrierNotReady
        }

        var held: [AccessGrant] = []
        defer {
            for grant in held.reversed() {
                provider.release(grant)
            }
        }

        // Prefer granting the container root first (reuses the cached container
        // handle across subdirectories so we don't burn XPC round trips per folder).
        let primaryRoot: String
        if let containerRoot, adlock_path_supported(containerRoot) {
            primaryRoot = AdPath.canonical(containerRoot)
        } else if let ref = AdPath.containerRef(forPath: canonical) {
            primaryRoot = ref.rootPath
        } else {
            primaryRoot = canonical
        }

        var rootError: Error?
        switch provider.grant(path: primaryRoot, write: write) {
        case .success(let grant):
            held.append(grant)
        case .failure(let error):
            rootError = error
        }

        if primaryRoot != canonical, held.isEmpty {
            switch provider.grant(path: canonical, write: write) {
            case .success(let grant):
                held.append(grant)
            case .failure(let error):
                throw rootError ?? error
            }
        }

        if held.isEmpty, let rootError {
            throw rootError
        }

        do {
            return try body(canonical)
        } catch let err as NSError where primaryRoot != canonical && Self.isPermissionDenied(err) {
            // Mirror WQAccess.m: if the container root grant didn't unlock this
            // deeper directory/file, retry with an explicit grant on the target path.
            if case .success(let targetGrant) = provider.grant(path: canonical, write: write) {
                held.append(targetGrant)
                return try body(canonical)
            }
            throw err
        }
    }

    private static func isPermissionDenied(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
            return true
        }
        if error.domain == NSPOSIXErrorDomain && (error.code == Int(EACCES) || error.code == Int(EPERM)) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isPermissionDenied(underlying)
        }
        return false
    }

    // MARK: - Container enumeration

    func enumerateContainers(
        provider: HotdogAccessProvider,
        includeSystem: Bool,
        log: @escaping @Sendable (String) -> Void
    ) async -> [ContainerInfo] {
        await withCheckedContinuation { continuation in
            Self.ioQueue.async {
                let containers = ContainerCatalog.enumerate(
                    provider: provider,
                    includeSystem: includeSystem,
                    log: log
                )
                continuation.resume(returning: containers)
            }
        }
    }

    // MARK: - Directory listing

    func listDirectory(
        provider: HotdogAccessProvider,
        path: String,
        containerRoot: String?
    ) async throws -> SandboxDirectorySnapshot {
        try await withCheckedThrowingContinuation { continuation in
            Self.ioQueue.async {
                do {
                    let snapshot = try self.listDirectorySync(
                        provider: provider,
                        path: path,
                        containerRoot: containerRoot
                    )
                    continuation.resume(returning: snapshot)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func listDirectorySync(
        provider: HotdogAccessProvider,
        path: String,
        containerRoot: String?
    ) throws -> SandboxDirectorySnapshot {
        try withScopedAccess(provider: provider, path: path, containerRoot: containerRoot) { canonical in
            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: canonical)
            } catch {
                throw error
            }

            let resolvedRoot = containerRoot.map(AdPath.canonical)
                ?? AdPath.containerRef(forPath: canonical)?.rootPath

            let isTruncated = names.count > Self.maxDirectoryEntries
            let slice = isTruncated ? Array(names.prefix(Self.maxDirectoryEntries)) : names

            var items: [SandboxItem] = []
            items.reserveCapacity(slice.count)

            let myUID = getuid()
            let myGID = getgid()

            for name in slice {
                let childPath = AdPath.joining(canonical, name)
                var st = stat()
                guard lstat(childPath, &st) == 0 else { continue }
                let item = Self.makeItem(
                    path: childPath,
                    name: name,
                    containerRoot: resolvedRoot,
                    st: st,
                    myUID: myUID,
                    myGID: myGID
                )
                items.append(item)
            }

            var dirStat = stat()
            let hasDirStat = lstat(canonical, &dirStat) == 0
            let dirModified = hasDirStat ? Self.date(from: dirStat.st_mtimespec) : nil
            let dirMode = hasDirStat ? (Int(dirStat.st_mode) & 0o777) : nil
            let dirSentinel = AdLockEngine.sentinelExists(inDirectory: canonical)

            return SandboxDirectorySnapshot(
                path: canonical,
                items: items,
                totalEntriesOnDisk: names.count,
                isTruncated: isTruncated,
                modifiedAt: dirModified,
                posixMode: dirMode,
                hasSentinel: dirSentinel
            )
        }
    }

    // MARK: - On-demand directory size

    func computeDirectorySize(
        provider: HotdogAccessProvider,
        path: String,
        containerRoot: String?
    ) async throws -> Int64 {
        try await withCheckedThrowingContinuation { continuation in
            Self.ioQueue.async {
                do {
                    let size = try self.withScopedAccess(
                        provider: provider,
                        path: path,
                        containerRoot: containerRoot
                    ) { canonical in
                        AdLockEngine.directorySize(atPath: canonical, maxDepth: 8)
                    }
                    continuation.resume(returning: size)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // MARK: - File preview loading

    func loadPreview(
        provider: HotdogAccessProvider,
        item: SandboxItem
    ) async throws -> SandboxPreviewPayload {
        try await withCheckedThrowingContinuation { continuation in
            Self.ioQueue.async {
                do {
                    let payload = try self.loadPreviewSync(provider: provider, item: item)
                    continuation.resume(returning: payload)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func loadPreviewSync(
        provider: HotdogAccessProvider,
        item: SandboxItem
    ) throws -> SandboxPreviewPayload {
        guard item.isRegularFile else {
            throw SandboxFileError.notRegularFile(item.name)
        }

        let maxBytes: Int
        if item.isImageFile {
            maxBytes = Self.maxImagePreviewBytes
        } else if item.isPlistFile || item.isJSONFile {
            maxBytes = Self.maxStructuredPreviewBytes
        } else {
            maxBytes = Self.maxTextPreviewBytes
        }

        let (data, totalSize) = try withScopedAccess(
            provider: provider,
            path: item.path,
            containerRoot: item.containerRoot
        ) { canonical -> (Data, Int64) in
            try Self.readRegularFilePrefix(path: canonical, maxBytes: maxBytes)
        }

        let isTruncated = totalSize > Int64(data.count)
        let hexData = data.prefix(Self.maxHexPreviewBytes)
        let hexDump = Self.formatHexDump(hexData)
        let textFallback = Self.decodeBestEffortText(data.prefix(Self.maxTextPreviewBytes))?.0

        // 1) Image
        if item.isImageFile, !isTruncated, !data.isEmpty {
            return SandboxPreviewPayload(
                item: item,
                kind: .image(data),
                rawPrefix: data,
                totalBytes: totalSize,
                isTruncated: false,
                textFallback: textFallback,
                hexDump: hexDump
            )
        }

        // 2) Plist (binary or XML; detect by extension or "bplist00" header)
        let looksLikeBinaryPlist = data.count >= 8 && data.prefix(8) == Data("bplist00".utf8)
        if (item.isPlistFile || looksLikeBinaryPlist), !isTruncated, !data.isEmpty {
            var format: PropertyListSerialization.PropertyListFormat = .xml
            if let plistObj = try? PropertyListSerialization.propertyList(
                from: data,
                options: [],
                format: &format
            ) {
                let formatLabel: String
                switch format {
                case .binary: formatLabel = "Binary Plist"
                case .xml: formatLabel = "XML Plist"
                case .openStep: formatLabel = "OpenStep Plist"
                @unknown default: formatLabel = "Plist"
                }
                let formatted = Self.formatPlistObject(plistObj)
                return SandboxPreviewPayload(
                    item: item,
                    kind: .plist(formatted: formatted, formatLabel: formatLabel),
                    rawPrefix: data,
                    totalBytes: totalSize,
                    isTruncated: false,
                    textFallback: textFallback ?? formatted,
                    hexDump: hexDump
                )
            }
        }

        // 3) JSON
        if item.isJSONFile, !isTruncated, !data.isEmpty,
           let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
           JSONSerialization.isValidJSONObject(obj),
           let pretty = try? JSONSerialization.data(
               withJSONObject: obj,
               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
           ),
           let prettyString = String(data: pretty, encoding: .utf8) {
            return SandboxPreviewPayload(
                item: item,
                kind: .json(formatted: prettyString),
                rawPrefix: data,
                totalBytes: totalSize,
                isTruncated: false,
                textFallback: prettyString,
                hexDump: hexDump
            )
        }

        // 4) Plain text (known text extension OR valid UTF-8 with low control-char ratio)
        if let (decoded, encName) = Self.decodeBestEffortText(data.prefix(Self.maxTextPreviewBytes)),
           item.isTextLikeFile || Self.looksLikeReadableText(decoded) {
            return SandboxPreviewPayload(
                item: item,
                kind: .text(content: decoded, encodingName: encName),
                rawPrefix: data,
                totalBytes: totalSize,
                isTruncated: isTruncated || data.count > Self.maxTextPreviewBytes,
                textFallback: decoded,
                hexDump: hexDump
            )
        }

        // 5) Binary fallback (Hex dump)
        return SandboxPreviewPayload(
            item: item,
            kind: .binary,
            rawPrefix: data,
            totalBytes: totalSize,
            isTruncated: totalSize > Int64(Self.maxHexPreviewBytes),
            textFallback: textFallback,
            hexDump: hexDump
        )
    }

    // MARK: - Thumbnail loading for Grid view

    func loadThumbnailData(
        provider: HotdogAccessProvider,
        item: SandboxItem
    ) async -> Data? {
        guard item.isImageFile, item.sizeBytes > 0, item.sizeBytes <= 8 * 1024 * 1024 else {
            return nil
        }
        let cacheKeyString = "\(item.path)#\(item.sizeBytes)"
        if let cached = thumbnailCache.object(forKey: cacheKeyString as NSString) {
            return cached as Data
        }
        return await withCheckedContinuation { continuation in
            Self.ioQueue.async {
                let data = try? self.withScopedAccess(
                    provider: provider,
                    path: item.path,
                    containerRoot: item.containerRoot
                ) { canonical -> Data in
                    let (bytes, _) = try Self.readRegularFilePrefix(
                        path: canonical,
                        maxBytes: 8 * 1024 * 1024
                    )
                    return bytes
                }
                if let data {
                    self.thumbnailCache.setObject(data as NSData, forKey: cacheKeyString as NSString, cost: data.count)
                }
                continuation.resume(returning: data)
            }
        }
    }

    // MARK: - Staging temporary copy for QuickLook & Share Sheet

    /// Copies a regular file into a unique folder under AdLock's own `tmp`
    /// directory while holding hotd0g grants. Out-of-process QuickLook and
    /// Share extensions can read our `tmp` copy without needing external grants.
    func stageCopyForExternalUse(
        provider: HotdogAccessProvider,
        item: SandboxItem
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            Self.ioQueue.async {
                do {
                    let url = try self.stageCopySync(provider: provider, item: item)
                    continuation.resume(returning: url)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func stageCopySync(
        provider: HotdogAccessProvider,
        item: SandboxItem
    ) throws -> URL {
        guard item.isRegularFile else {
            throw SandboxFileError.notRegularFile(item.name)
        }
        if item.sizeBytes > Self.maxStageCopyBytes {
            throw SandboxFileError.fileTooLarge(item.name, Self.maxStageCopyBytes)
        }

        let stagingDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(Self.stagingPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let safeName = item.name.isEmpty ? "file" : item.name.replacingOccurrences(of: "/", with: "_")
        let destURL = stagingDir.appendingPathComponent(safeName, isDirectory: false)

        do {
            try withScopedAccess(
                provider: provider,
                path: item.path,
                containerRoot: item.containerRoot
            ) { canonical in
                try Self.streamCopyRegularFile(from: canonical, to: destURL.path, maxBytes: Self.maxStageCopyBytes)
            }
            return destURL
        } catch {
            try? FileManager.default.removeItem(at: stagingDir)
            throw error
        }
    }

    static func removeStagedCopy(at fileURL: URL) {
        let dir = fileURL.deletingLastPathComponent()
        guard dir.lastPathComponent.hasPrefix(stagingPrefix) else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    /// Removes leftover `AdLockSandboxPreview-*` folders in `tmp`.
    static func sweepStaleStagedCopies() {
        ioQueue.async {
            let tmp = NSTemporaryDirectory()
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: tmp) else { return }
            let cutoff = Date().addingTimeInterval(-3600)
            for name in names where name.hasPrefix(stagingPrefix) {
                let fullPath = (tmp as NSString).appendingPathComponent(name)
                if let attrs = try? FileManager.default.attributesOfItem(atPath: fullPath),
                   let mod = attrs[.modificationDate] as? Date,
                   mod > cutoff {
                    continue
                }
                try? FileManager.default.removeItem(atPath: fullPath)
            }
        }
    }

    // MARK: - Low-level POSIX helpers

    private static func makeItem(
        path: String,
        name: String,
        containerRoot: String?,
        st: stat,
        myUID: uid_t,
        myGID: gid_t
    ) -> SandboxItem {
        let fmt = st.st_mode & S_IFMT
        let kind: SandboxItemKind
        switch fmt {
        case S_IFDIR: kind = .directory
        case S_IFREG: kind = .regularFile
        case S_IFLNK: kind = .symlink
        default: kind = .other
        }

        let mode = Int(st.st_mode) & 0o777
        let readable = isStatReadable(st: st, myUID: myUID, myGID: myGID)
        let size = fmt == S_IFREG ? max(0, Int64(st.st_size)) : 0
        let allocated = st.st_blocks > 0 ? Int64(st.st_blocks) * 512 : 0

        let sentinel: Bool
        if kind == .directory && readable {
            sentinel = AdLockEngine.sentinelExists(inDirectory: path)
        } else {
            sentinel = false
        }

        let symlinkTarget: String?
        if kind == .symlink {
            symlinkTarget = readSymlinkTarget(path: path)
        } else {
            symlinkTarget = nil
        }

        let relPath: String?
        if let containerRoot, path.hasPrefix(containerRoot + "/") {
            relPath = String(path.dropFirst(containerRoot.count + 1))
        } else if let containerRoot, path == containerRoot {
            relPath = ""
        } else {
            relPath = nil
        }

        return SandboxItem(
            path: path,
            name: name,
            containerRoot: containerRoot,
            relativePath: relPath,
            kind: kind,
            sizeBytes: size,
            allocatedBytes: allocated,
            modifiedAt: date(from: st.st_mtimespec),
            createdAt: date(from: st.st_birthtimespec),
            posixMode: mode,
            ownerUID: st.st_uid,
            ownerGID: st.st_gid,
            inode: st.st_ino,
            isReadable: readable,
            hasAdSentinel: sentinel,
            symlinkTarget: symlinkTarget
        )
    }

    private static func isStatReadable(st: stat, myUID: uid_t, myGID: gid_t) -> Bool {
        let isDir = (st.st_mode & S_IFMT) == S_IFDIR
        let needOwner: mode_t = isDir ? (S_IRUSR | S_IXUSR) : S_IRUSR
        let needGroup: mode_t = isDir ? (S_IRGRP | S_IXGRP) : S_IRGRP
        let needOther: mode_t = isDir ? (S_IROTH | S_IXOTH) : S_IROTH

        if st.st_uid == myUID {
            return (st.st_mode & needOwner) == needOwner
        }
        if st.st_gid == myGID {
            return (st.st_mode & needGroup) == needGroup
        }
        return (st.st_mode & needOther) == needOther
    }

    private static func readSymlinkTarget(path: String) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let len = readlink(path, &buffer, Int(PATH_MAX))
        guard len > 0 else { return nil }
        buffer[len] = 0
        return String(cString: buffer)
    }

    private static func date(from ts: timespec) -> Date? {
        guard ts.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(ts.tv_sec) + Double(ts.tv_nsec) / 1_000_000_000.0)
    }

    private static func readRegularFilePrefix(path: String, maxBytes: Int) throws -> (Data, Int64) {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else {
            let err = errno
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(err),
                userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(err))]
            )
        }
        defer { Darwin.close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            let err = errno
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(err),
                userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(err))]
            )
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw SandboxFileError.notRegularFile(AdPath.lastComponent(path))
        }

        let totalSize = max(0, Int64(st.st_size))
        let toRead = min(Int(min(totalSize, Int64(Int.max))), maxBytes)
        if toRead == 0 {
            return (Data(), totalSize)
        }

        var data = Data()
        data.reserveCapacity(toRead)
        var buf = [UInt8](repeating: 0, count: min(65_536, toRead))
        var remaining = toRead

        while remaining > 0 {
            let chunk = min(remaining, buf.count)
            let n = buf.withUnsafeMutableBytes { ptr -> Int in
                guard let base = ptr.baseAddress else { return -1 }
                return Darwin.read(fd, base, chunk)
            }
            if n < 0 {
                if errno == EINTR { continue }
                let err = errno
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(err),
                    userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(err))]
                )
            }
            if n == 0 { break }
            data.append(buf, count: n)
            remaining -= n
        }

        return (data, totalSize)
    }

    private static func streamCopyRegularFile(from srcPath: String, to dstPath: String, maxBytes: Int64) throws {
        let inFD = Darwin.open(srcPath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard inFD >= 0 else {
            let err = errno
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(err),
                userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(err))]
            )
        }
        defer { Darwin.close(inFD) }

        var st = stat()
        guard fstat(inFD, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            throw SandboxFileError.notRegularFile(AdPath.lastComponent(srcPath))
        }
        if Int64(st.st_size) > maxBytes {
            throw SandboxFileError.fileTooLarge(AdPath.lastComponent(srcPath), maxBytes)
        }

        let outFD = Darwin.open(dstPath, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard outFD >= 0 else {
            let err = errno
            throw SandboxFileError.copyFailed(String(cString: strerror(err)))
        }
        defer { Darwin.close(outFD) }

        let bufSize = 65_536
        var buf = [UInt8](repeating: 0, count: bufSize)
        var copied: Int64 = 0
        while true {
            let n = buf.withUnsafeMutableBytes { ptr -> Int in
                guard let base = ptr.baseAddress else { return -1 }
                return Darwin.read(inFD, base, bufSize)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw SandboxFileError.copyFailed(String(cString: strerror(errno)))
            }
            if n == 0 { break }
            copied += Int64(n)
            if copied > maxBytes {
                throw SandboxFileError.fileTooLarge(AdPath.lastComponent(srcPath), maxBytes)
            }
            var written = 0
            while written < n {
                let w = buf.withUnsafeBytes { ptr -> Int in
                    guard let base = ptr.baseAddress else { return -1 }
                    return Darwin.write(outFD, base.advanced(by: written), n - written)
                }
                if w < 0 {
                    if errno == EINTR { continue }
                    throw SandboxFileError.copyFailed(String(cString: strerror(errno)))
                }
                written += w
            }
        }
    }

    // MARK: - Formatting helpers

    private static func decodeBestEffortText(_ data: Data) -> (String, String)? {
        if data.isEmpty { return ("", "UTF-8") }
        if let utf8 = String(data: data, encoding: .utf8) {
            return (utf8, "UTF-8")
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return (utf16, "UTF-16")
        }
        if let latin = String(data: data, encoding: .isoLatin1) {
            return (latin, "ISO-8859-1")
        }
        return nil
    }

    private static func looksLikeReadableText(_ text: String) -> Bool {
        guard !text.isEmpty else { return true }
        let sample = text.unicodeScalars.prefix(4096)
        var controlCount = 0
        for scalar in sample {
            if scalar.value == 0 { return false }
            if scalar.value < 32 && scalar.value != 9 && scalar.value != 10 && scalar.value != 13 {
                controlCount += 1
            }
        }
        return Double(controlCount) / Double(max(1, sample.count)) < 0.05
    }

    private static func formatPlistObject(_ obj: Any) -> String {
        if let xmlData = try? PropertyListSerialization.data(
            fromPropertyList: obj,
            format: .xml,
            options: 0
        ), let xml = String(data: xmlData, encoding: .utf8) {
            return xml
        }
        return String(describing: obj)
    }

    static func formatHexDump(_ data: Data) -> String {
        if data.isEmpty { return "(空文件)" }
        var lines: [String] = []
        lines.reserveCapacity((data.count + 15) / 16)
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hexPart = chunk.enumerated().map { idx, b in
                let sep = idx == 7 ? "  " : " "
                return String(format: "%02x%@", b, idx + 1 == chunk.count ? "" : sep)
            }.joined()
            let paddedHex = hexPart.padding(toLength: 48, withPad: " ", startingAt: 0)
            let asciiPart = chunk.map { b -> String in
                (b >= 32 && b <= 126) ? String(UnicodeScalar(b)) : "."
            }.joined()
            lines.append(String(format: "%08x  %@  |%@|", offset, paddedHex, asciiPart))
            offset += 16
        }
        return lines.joined(separator: "\n")
    }
}
