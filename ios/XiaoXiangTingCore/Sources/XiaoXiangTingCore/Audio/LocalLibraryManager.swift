import Foundation
import AVFoundation

// MARK: - Local Import Result & Errors

public struct LocalImportResult: Sendable, Equatable {
    public var importedTracks: [TrackRecord]
    public var skippedCount: Int
    public var failedCount: Int
    public var totalBytesCopied: Int64

    public init(
        importedTracks: [TrackRecord] = [],
        skippedCount: Int = 0,
        failedCount: Int = 0,
        totalBytesCopied: Int64 = 0
    ) {
        self.importedTracks = importedTracks
        self.skippedCount = skippedCount
        self.failedCount = failedCount
        self.totalBytesCopied = totalBytesCopied
    }
}

public enum LocalLibraryError: Error, LocalizedError, Sendable, Equatable {
    case directoryUnavailable
    case copyFailed(String)

    public var errorDescription: String? {
        switch self {
        case .directoryUnavailable:
            return "无法创建本机音频曲库目录"
        case .copyFailed(let detail):
            return "导入音频文件失败：\(detail)"
        }
    }
}

// MARK: - LocalLibraryManager

/// Manages permanently imported local audio files inside `<AppSupport>/XiaoXiangTing/ImportedLibrary`.
///
/// Key guarantees:
/// - Copies files into App Sandbox so deleting original files in Files/WeChat/Quark never breaks playback.
/// - Completely isolated from `Caches/AudioCache` so LRU cache eviction NEVER deletes user-imported audio.
/// - Reuses `NASMatcher` to automatically classify imported folders into roadmap stages/series,
///   routing unmatched folders cleanly into `stage-extra` grouped by their folder name.
public final class LocalLibraryManager: Sendable {
    public let libraryDirectory: URL

    public init(libraryDirectory: URL? = nil) throws {
        if let explicit = libraryDirectory {
            self.libraryDirectory = explicit
        } else {
            guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
                throw LocalLibraryError.directoryUnavailable
            }
            self.libraryDirectory = appSupport
                .appendingPathComponent("XiaoXiangTing", isDirectory: true)
                .appendingPathComponent("ImportedLibrary", isDirectory: true)
        }
        try FileManager.default.createDirectory(at: self.libraryDirectory, withIntermediateDirectories: true)
    }

    public func fileURL(forLocalLibraryPath relativeFilename: String) -> URL {
        libraryDirectory.appendingPathComponent(relativeFilename, isDirectory: false)
    }

    public func deleteLocalFile(relativeFilename: String) {
        let url = fileURL(forLocalLibraryPath: relativeFilename)
        try? FileManager.default.removeItem(at: url)
    }

    public func deleteAllLocalFiles() {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(at: libraryDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for file in contents {
            try? fm.removeItem(at: file)
        }
    }

    public func totalStorageBytes() -> Int64 {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: libraryDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for url in contents {
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    // MARK: - Import Files & Folders (Copy into Sandbox + Auto-Match Roadmap)

    public func importURLs(
        _ urls: [URL],
        matcher: NASMatcher,
        existingTracks: [TrackRecord],
        folderBindings: [FolderBinding] = [],
        defaultFolderName: String = "手机导入音频",
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) async -> LocalImportResult {
        var discovered: [(sourceURL: URL, virtualRelativePath: String, fileSize: Int64)] = []
        var failedCount = 0

        // Keep security-scoped access alive on parent picked URLs until all discovered child files are copied
        var accessedSecurityURLs: [URL] = []
        defer {
            for url in accessedSecurityURLs {
                url.stopAccessingSecurityScopedResource()
            }
        }

        for pickedURL in urls {
            if pickedURL.startAccessingSecurityScopedResource() {
                accessedSecurityURLs.append(pickedURL)
            }

            let isDirectory = (try? pickedURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                let rootFolderName = pickedURL.lastPathComponent.isEmpty ? defaultFolderName : pickedURL.lastPathComponent
                let fm = FileManager.default
                let baseStandardized = pickedURL.standardizedFileURL.path
                if let enumerator = fm.enumerator(
                    at: pickedURL,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) {
                    while let nextObj = enumerator.nextObject() {
                        guard let fileURL = nextObj as? URL else { continue }
                        let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                        if values?.isDirectory == true { continue }

                        let fullStd = fileURL.standardizedFileURL.path
                        let suffix: String
                        if fullStd.hasPrefix(baseStandardized) {
                            suffix = String(fullStd.dropFirst(baseStandardized.count))
                        } else {
                            suffix = "/\(fileURL.lastPathComponent)"
                        }
                        let virtualPath = NASMatcher.normalizePath("/本地导入/\(rootFolderName)\(suffix)")
                        let size = Int64(values?.fileSize ?? 0)
                        discovered.append((fileURL, virtualPath, size))
                    }
                }
            } else {
                let size = Int64((try? pickedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                let filename = pickedURL.lastPathComponent
                let virtualPath = NASMatcher.normalizePath("/本地导入/\(defaultFolderName)/\(filename)")
                discovered.append((pickedURL, virtualPath, size))
            }
        }

        // Index existing local tracks by fingerprint + relativePath to avoid duplicate copies
        var existingByPath: [String: TrackRecord] = [:]
        var existingByFingerprint: [String: TrackRecord] = [:]
        for tr in existingTracks where tr.sourceKind == .local && !tr.isMissing {
            existingByPath[NASMatcher.normalizePath(tr.relativePath)] = tr
            existingByFingerprint[tr.fileFingerprint] = tr
        }

        var importedTracks: [TrackRecord] = []
        var skippedCount = 0
        var totalBytesCopied: Int64 = 0

        for entry in discovered {
            let webdavProxy = WebDAVFileItem(
                relativePath: entry.virtualRelativePath,
                isCollection: false,
                fileSizeBytes: entry.fileSize
            )
            let matchResult = matcher.match(item: webdavProxy, folderBindings: folderBindings)
            guard case .matched(let detail) = matchResult else {
                skippedCount += 1
                continue
            }

            // Skip if already imported and sandbox file still exists
            if let existing = existingByPath[detail.relativePath] ?? existingByFingerprint[detail.fileFingerprint],
               let existingLocal = existing.localLibraryPath,
               FileManager.default.fileExists(atPath: fileURL(forLocalLibraryPath: existingLocal).path) {
                skippedCount += 1
                continue
            }

            let trackId = EventIDGenerator.nextID()
            let ext = entry.sourceURL.pathExtension.isEmpty ? "mp3" : entry.sourceURL.pathExtension.lowercased()
            let storedFilename = "\(trackId).\(ext)"
            let destURL = fileURL(forLocalLibraryPath: storedFilename)

            do {
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try FileManager.default.removeItem(at: destURL)
                }
                try FileManager.default.copyItem(at: entry.sourceURL, to: destURL)
            } catch {
                failedCount += 1
                continue
            }

            let actualSize = Int64((try? destURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? Int(detail.fileSizeBytes))
            let finalSize = actualSize > 0 ? actualSize : detail.fileSizeBytes
            let finalFingerprint = (finalSize != detail.fileSizeBytes)
                ? matcher.fingerprint(relativePath: detail.relativePath, fileSizeBytes: finalSize)
                : detail.fileFingerprint
            totalBytesCopied += max(0, finalSize)

            let durationSec = await Self.inspectAudioDurationSeconds(at: destURL)

            let record = TrackRecord(
                id: trackId,
                relativePath: detail.relativePath,
                fileFingerprint: finalFingerprint,
                fileSizeBytes: finalSize,
                displayTitle: detail.displayTitle,
                stageId: detail.stageId,
                seriesId: detail.seriesId,
                categoryKey: detail.categoryKey,
                subLevel: detail.subLevel,
                durationSec: durationSec,
                isFavorite: false,
                isRead: false,
                isMissing: false,
                cachedLocalPath: nil,
                sourceKind: .local,
                localLibraryPath: storedFilename,
                remoteFileId: nil,
                updatedAt: nowMs
            )
            importedTracks.append(record)
            existingByPath[detail.relativePath] = record
            existingByFingerprint[detail.fileFingerprint] = record
        }

        return LocalImportResult(
            importedTracks: importedTracks,
            skippedCount: skippedCount,
            failedCount: failedCount,
            totalBytesCopied: totalBytesCopied
        )
    }

    private static func inspectAudioDurationSeconds(at url: URL) async -> Int {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else {
            return 0
        }
        let sec = duration.seconds
        guard sec.isFinite && sec > 0 else { return 0 }
        return Int(sec.rounded())
    }
}
