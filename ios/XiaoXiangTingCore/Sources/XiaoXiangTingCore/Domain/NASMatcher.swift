import Foundation

// MARK: - NAS Scanner & Matcher Types

public struct WebDAVFileItem: Codable, Sendable, Equatable, Hashable {
    public var relativePath: String
    public var isCollection: Bool
    public var fileSizeBytes: Int64

    public init(relativePath: String, isCollection: Bool, fileSizeBytes: Int64 = 0) {
        self.relativePath = relativePath
        self.isCollection = isCollection
        self.fileSizeBytes = max(0, fileSizeBytes)
    }
}

public enum NASIgnoreReason: String, Codable, Sendable, Equatable, Hashable {
    case webdavCollectionNotAudio = "webdav_collection_not_audio"
    case hiddenEntry = "hidden_entry"
    case unsupportedExtension = "unsupported_extension"
    case auxiliaryTrackKeyword = "auxiliary_track_keyword"
}

public enum NASMatchTier: Int, Codable, Sendable, Comparable, Hashable {
    case fallbackExtra = 0
    case seriesOnlyFallback = 1
    case seriesNoLevelRule = 2
    case seriesAndLevel = 3
    case manualFolderBinding = 4

    public static func < (lhs: NASMatchTier, rhs: NASMatchTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct NASMatchDetail: Sendable, Equatable, Hashable {
    public var relativePath: String
    public var displayTitle: String
    public var stageId: String
    public var seriesId: String
    public var categoryKey: CategoryKey
    public var subLevel: String?
    public var matchTier: NASMatchTier
    public var fileFingerprint: String
    public var fileSizeBytes: Int64

    public init(
        relativePath: String,
        displayTitle: String,
        stageId: String,
        seriesId: String,
        categoryKey: CategoryKey,
        subLevel: String?,
        matchTier: NASMatchTier,
        fileFingerprint: String,
        fileSizeBytes: Int64
    ) {
        self.relativePath = relativePath
        self.displayTitle = displayTitle
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.subLevel = subLevel
        self.matchTier = matchTier
        self.fileFingerprint = fileFingerprint
        self.fileSizeBytes = fileSizeBytes
    }
}

public enum NASMatchResult: Sendable, Equatable, Hashable {
    case matched(NASMatchDetail)
    case ignored(reason: NASIgnoreReason)

    public var isIgnored: Bool {
        if case .ignored = self { return true }
        return false
    }

    public var ignoreReason: NASIgnoreReason? {
        if case .ignored(let reason) = self { return reason }
        return nil
    }

    public var detail: NASMatchDetail? {
        if case .matched(let d) = self { return d }
        return nil
    }
}

public struct ScanReconcileResult: Sendable, Equatable {
    public var tracks: [TrackRecord]
    public var newlyAddedCount: Int
    public var relinkedCount: Int
    public var missingCount: Int
    public var ignoredCount: Int

    public init(
        tracks: [TrackRecord],
        newlyAddedCount: Int,
        relinkedCount: Int,
        missingCount: Int,
        ignoredCount: Int
    ) {
        self.tracks = tracks
        self.newlyAddedCount = newlyAddedCount
        self.relinkedCount = relinkedCount
        self.missingCount = missingCount
        self.ignoredCount = ignoredCount
    }
}

public struct TrackBookGroup: Identifiable, Sendable, Equatable, Hashable {
    public var id: String
    public var title: String
    public var stageId: String
    public var seriesId: String
    public var categoryKey: CategoryKey
    public var folderPath: String
    public var tracks: [TrackRecord]
    public var isGroupedFolder: Bool

    public init(
        id: String,
        title: String,
        stageId: String,
        seriesId: String,
        categoryKey: CategoryKey,
        folderPath: String,
        tracks: [TrackRecord],
        isGroupedFolder: Bool
    ) {
        self.id = id
        self.title = title
        self.stageId = stageId
        self.seriesId = seriesId
        self.categoryKey = categoryKey
        self.folderPath = folderPath
        self.tracks = tracks
        self.isGroupedFolder = isGroupedFolder
    }

    public var primaryTrackId: String {
        tracks.first?.id ?? id
    }

    public var totalDurationSec: Int {
        tracks.reduce(0) { $0 + $1.durationSec }
    }

    public var isRead: Bool {
        !tracks.isEmpty && tracks.allSatisfy(\.isRead)
    }

    public var isFavorite: Bool {
        tracks.contains(where: \.isFavorite)
    }
}

// MARK: - Compiled Regex Wrapper (Thread-Safe NSRegularExpression)

private struct CompiledRegex: @unchecked Sendable {
    let regex: NSRegularExpression

    init?(_ pattern: String) {
        guard let r = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        self.regex = r
    }

    func matches(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    func firstCaptureGroup(_ text: String, group: Int = 1) -> String? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              group < match.numberOfRanges else {
            return nil
        }
        let nsRange = match.range(at: group)
        guard nsRange.location != NSNotFound, let swiftRange = Range(nsRange, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }
}

private struct CompiledSeriesRule: Sendable {
    let stageId: String
    let stageOrder: Int
    let series: RoadmapSeries
    let dirRegex: CompiledRegex
    let levelRegex: CompiledRegex?
}

// MARK: - NAS Matcher

/// Deterministic, data-driven NAS WebDAV path matcher backed by `shared/roadmap_seed.json`.
public final class NASMatcher: Sendable {
    public let seed: RoadmapSeed
    private let compiledRules: [CompiledSeriesRule]
    private let filenameLeadingPrefixRegex: CompiledRegex?
    private let supportedExtensions: Set<String>
    private let excludeASCIIRegexes: [CompiledRegex]
    private let excludePlainKeywords: [String]
    private let unicodeDashes: [String]
    private let hiddenPrefixes: [String]

    public init(seed: RoadmapSeed) {
        self.seed = seed
        self.supportedExtensions = Set(seed.globalScannerRules.supportedAudioExtensions.map { $0.lowercased() })
        self.unicodeDashes = seed.globalScannerRules.normalizeUnicodeDashes
        self.hiddenPrefixes = seed.globalScannerRules.ignoreHiddenPrefixes
        self.filenameLeadingPrefixRegex = CompiledRegex(seed.matchingContract.filenameLeadingLevelPrefixRegex)

        var asciiRegs: [CompiledRegex] = []
        var plainKws: [String] = []
        for kw in seed.globalScannerRules.excludeFilenameKeywords {
            let lower = kw.lowercased()
            let isPureASCII = lower.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil) }
            if isPureASCII, let reg = CompiledRegex("(?:^|[^a-z0-9])\(NSRegularExpression.escapedPattern(for: lower))(?:$|[^a-z0-9])") {
                asciiRegs.append(reg)
            } else {
                plainKws.append(lower)
            }
        }
        self.excludeASCIIRegexes = asciiRegs
        self.excludePlainKeywords = plainKws

        var rules: [CompiledSeriesRule] = []
        for stage in seed.orderedStages {
            for series in stage.series {
                guard let dirReg = CompiledRegex(series.matchRule.dirRegex) else { continue }
                let levelReg = series.matchRule.levelRegex.flatMap { CompiledRegex($0) }
                rules.append(
                    CompiledSeriesRule(
                        stageId: stage.id,
                        stageOrder: stage.order,
                        series: series,
                        dirRegex: dirReg,
                        levelRegex: levelReg
                    )
                )
            }
        }
        self.compiledRules = rules
    }

    // MARK: - Normalization & Fingerprint Helpers

    public func normalizeDashes(_ text: String) -> String {
        var result = text
        for dash in unicodeDashes {
            result = result.replacingOccurrences(of: dash, with: "-")
        }
        return result
    }

    public static func normalizePath(_ path: String) -> String {
        var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while p.contains("//") {
            p = p.replacingOccurrences(of: "//", with: "/")
        }
        if !p.hasPrefix("/") {
            p = "/" + p
        }
        if p.count > 1 && p.hasSuffix("/") {
            p.removeLast()
        }
        return p
    }

    /// Generates `normalize(filename):file_size_bytes` for rename/move relinking.
    public func fingerprint(relativePath: String, fileSizeBytes: Int64) -> String {
        let filename = Self.extractFilename(from: relativePath)
        let normalized = normalizeDashes(filename)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return "\(normalized):\(fileSizeBytes)"
    }

    public static func fingerprint(
        relativePath: String,
        fileSizeBytes: Int64,
        unicodeDashes: [String] = ["–", "—", "－", "―"]
    ) -> String {
        var name = extractFilename(from: relativePath)
        for dash in unicodeDashes {
            name = name.replacingOccurrences(of: dash, with: "-")
        }
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(normalized):\(fileSizeBytes)"
    }

    public static func extractFilename(from relativePath: String) -> String {
        let trimmed = relativePath.hasSuffix("/") ? String(relativePath.dropLast()) : relativePath
        guard let slashIdx = trimmed.lastIndex(of: "/") else { return trimmed }
        return String(trimmed[trimmed.index(after: slashIdx)...])
    }

    public static func extractDirectoryPath(from relativePath: String) -> String {
        let trimmed = normalizePath(relativePath)
        guard let slashIdx = trimmed.lastIndex(of: "/") else { return "/" }
        let parent = String(trimmed[..<slashIdx])
        return parent.isEmpty ? "/" : parent
    }

    public static func displayTitle(fromFilename filename: String) -> String {
        guard let dotIdx = filename.lastIndex(of: "."), dotIdx > filename.startIndex else {
            return filename
        }
        return String(filename[..<dotIdx])
    }

    /// Extracts leading level prefix from a filename (without scanning full title words).
    public func extractFilenameLeadingPrefix(from filename: String) -> String? {
        let stem = Self.displayTitle(fromFilename: filename)
        let normalized = normalizeDashes(stem).lowercased()
        return filenameLeadingPrefixRegex?.firstCaptureGroup(normalized, group: 1)
    }

    // MARK: - Single File Matching

    public func match(
        item: WebDAVFileItem,
        folderBindings: [FolderBinding] = []
    ) -> NASMatchResult {
        // 1. WebDAV collection check: NEVER treat a collection (even named *.MP3/) as audio
        if item.isCollection {
            return .ignored(reason: .webdavCollectionNotAudio)
        }

        let normalizedFullPath = Self.normalizePath(item.relativePath)
        let components = normalizedFullPath.split(separator: "/").map(String.init)
        guard let filename = components.last, !filename.isEmpty else {
            return .ignored(reason: .unsupportedExtension)
        }

        // 2. Hidden / system prefix check across all path components
        for comp in components {
            if hiddenPrefixes.contains(where: { comp.hasPrefix($0) }) {
                return .ignored(reason: .hiddenEntry)
            }
        }

        // 3. Supported audio extension check
        let lowerFilename = filename.lowercased()
        let hasAudioExt = supportedExtensions.contains { lowerFilename.hasSuffix($0) }
        if !hasAudioExt {
            return .ignored(reason: .unsupportedExtension)
        }

        // 4. Auxiliary track keyword filter (伴奏 / 慢速 / 跟读 / 纯音乐 / 朗读版 / bgm / instrumental / slow)
        let stemLower = normalizeDashes(Self.displayTitle(fromFilename: filename)).lowercased()
        for kw in excludePlainKeywords where stemLower.contains(kw) {
            return .ignored(reason: .auxiliaryTrackKeyword)
        }
        for reg in excludeASCIIRegexes where reg.matches(stemLower) {
            return .ignored(reason: .auxiliaryTrackKeyword)
        }

        let dirPath = Self.extractDirectoryPath(from: normalizedFullPath)
        let title = Self.displayTitle(fromFilename: filename)
        let fp = fingerprint(relativePath: normalizedFullPath, fileSizeBytes: item.fileSizeBytes)

        // 5. Priority 1: Manual folder binding (preferring deepest matching folder path)
        if let binding = bestFolderBinding(forDirectory: dirPath, bindings: folderBindings) {
            return .matched(
                NASMatchDetail(
                    relativePath: normalizedFullPath,
                    displayTitle: title,
                    stageId: binding.stageId,
                    seriesId: binding.seriesId,
                    categoryKey: binding.categoryKey,
                    subLevel: extractFilenameLeadingPrefix(from: filename)?.uppercased(),
                    matchTier: .manualFolderBinding,
                    fileFingerprint: fp,
                    fileSizeBytes: item.fileSizeBytes
                )
            )
        }

        // 6. Directory-level matching + filename leading level prefix extraction
        let dirSegments = Array(components.dropLast())
        let normalizedDirSegments = dirSegments.map { normalizeDashes($0).lowercased() }
        let normalizedDirPath = "/" + normalizedDirSegments.joined(separator: "/")
        let leadingPrefix = extractFilenameLeadingPrefix(from: filename)

        struct CandidateMatch {
            let rule: CompiledSeriesRule
            let tier: NASMatchTier
            let levelDepth: Int
            let matchedSubLevel: String?
        }

        var best: CandidateMatch?

        for rule in compiledRules {
            // Series dirRegex matches directory segments ONLY (never full filename)
            let dirMatched = rule.dirRegex.matches(normalizedDirPath)
            guard dirMatched else { continue }

            let tier: NASMatchTier
            var levelDepth = -1
            var matchedSubLevel: String?

            if let levelRegex = rule.levelRegex {
                // Check filename leading prefix first (deepest), then directory segments from deepest to shallowest,
                // then full directory path as fallback for cross-segment patterns.
                var foundLevel = false
                if let prefix = leadingPrefix, levelRegex.matches(prefix) {
                    foundLevel = true
                    levelDepth = normalizedDirSegments.count + 1
                    matchedSubLevel = prefix.uppercased()
                }
                if !foundLevel {
                    for idx in stride(from: normalizedDirSegments.count - 1, through: 0, by: -1) {
                        let seg = normalizedDirSegments[idx]
                        if levelRegex.matches(seg) {
                            foundLevel = true
                            levelDepth = idx + 1
                            matchedSubLevel = levelRegex.firstCaptureGroup(seg, group: 1)?.uppercased()
                            break
                        }
                    }
                }
                if !foundLevel && levelRegex.matches(normalizedDirPath) {
                    foundLevel = true
                    levelDepth = 0
                }
                tier = foundLevel ? .seriesAndLevel : .seriesOnlyFallback
            } else {
                tier = .seriesNoLevelRule
            }

            let candidate = CandidateMatch(
                rule: rule,
                tier: tier,
                levelDepth: levelDepth,
                matchedSubLevel: matchedSubLevel ?? leadingPrefix?.uppercased()
            )

            if let currentBest = best {
                if bestComparator(
                    tierL: candidate.tier,
                    levelDepthL: candidate.levelDepth,
                    stageOrderL: candidate.rule.stageOrder,
                    externalL: candidate.rule.series.externalOnly,
                    tierR: currentBest.tier,
                    levelDepthR: currentBest.levelDepth,
                    stageOrderR: currentBest.rule.stageOrder,
                    externalR: currentBest.rule.series.externalOnly
                ) {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }

        if let winner = best {
            return .matched(
                NASMatchDetail(
                    relativePath: normalizedFullPath,
                    displayTitle: title,
                    stageId: winner.rule.stageId,
                    seriesId: winner.rule.series.id,
                    categoryKey: winner.rule.series.categoryKey,
                    subLevel: winner.matchedSubLevel,
                    matchTier: winner.tier,
                    fileFingerprint: fp,
                    fileSizeBytes: item.fileSizeBytes
                )
            )
        }

        // 7. Unmatched audio routes to stage-extra clustered by parent folder
        let parentName = dirSegments.last ?? "root"
        let extraSeriesId = "extra-folder-\(Self.stableSlug(dirPath, fallback: parentName))"
        return .matched(
            NASMatchDetail(
                relativePath: normalizedFullPath,
                displayTitle: title,
                stageId: "stage-extra",
                seriesId: extraSeriesId,
                categoryKey: .explore,
                subLevel: leadingPrefix?.uppercased(),
                matchTier: .fallbackExtra,
                fileFingerprint: fp,
                fileSizeBytes: item.fileSizeBytes
            )
        )
    }

    // MARK: - Full Scan Reconciliation (Rename / Move Relinking + Soft Missing)

    /// Reconciles freshly scanned WebDAV items against existing local tracks:
    /// 1. Exact `relativePath` match updates metadata while keeping UUID, favorite, read, cache.
    /// 2. Missing old tracks are relinked to newly discovered paths by `fileFingerprint`,
    ///    or by unique `fileSizeBytes` when unambiguous.
    /// 3. Unseen old tracks are marked `isMissing = true` without deleting historical events.
    public func reconcileScan(
        existingTracks: [TrackRecord],
        scannedItems: [WebDAVFileItem],
        folderBindings: [FolderBinding] = [],
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> ScanReconcileResult {
        var matchedDetails: [NASMatchDetail] = []
        var ignoredCount = 0

        for item in scannedItems {
            switch match(item: item, folderBindings: folderBindings) {
            case .matched(let detail):
                matchedDetails.append(detail)
            case .ignored:
                ignoredCount += 1
            }
        }

        // Deduplicate by normalized relativePath
        var scannedByPath: [String: NASMatchDetail] = [:]
        for detail in matchedDetails {
            scannedByPath[detail.relativePath] = detail
        }

        var existingByPath: [String: TrackRecord] = [:]
        for track in existingTracks {
            existingByPath[Self.normalizePath(track.relativePath)] = track
        }

        var resultTracks: [TrackRecord] = []
        var claimedExistingIds = Set<String>()
        var unmatchedNewDetails: [NASMatchDetail] = []

        // Pass 1: Exact relativePath matches (sorted keys ensure deterministic relinking order in Pass 2)
        for path in scannedByPath.keys.sorted() {
            guard let detail = scannedByPath[path] else { continue }
            if var existing = existingByPath[path] {
                existing.relativePath = detail.relativePath
                existing.fileFingerprint = detail.fileFingerprint
                existing.fileSizeBytes = detail.fileSizeBytes
                existing.displayTitle = detail.displayTitle
                existing.stageId = detail.stageId
                existing.seriesId = detail.seriesId
                existing.categoryKey = detail.categoryKey
                existing.subLevel = detail.subLevel
                existing.isMissing = false
                existing.updatedAt = nowMs
                resultTracks.append(existing)
                claimedExistingIds.insert(existing.id)
            } else {
                unmatchedNewDetails.append(detail)
            }
        }

        // Unclaimed existing tracks are candidates for rename/move relinking
        var unclaimedExisting = existingTracks.filter { !claimedExistingIds.contains($0.id) }

        // Index unclaimed existing tracks by fingerprint
        var fpBuckets: [String: [TrackRecord]] = [:]
        for track in unclaimedExisting {
            fpBuckets[track.fileFingerprint, default: []].append(track)
        }

        var relinkedCount = 0
        var stillUnmatchedDetails: [NASMatchDetail] = []

        // Pass 2: Fingerprint relinking
        for detail in unmatchedNewDetails {
            if var bucket = fpBuckets[detail.fileFingerprint], !bucket.isEmpty {
                var relinked = bucket.removeFirst()
                fpBuckets[detail.fileFingerprint] = bucket
                claimedExistingIds.insert(relinked.id)

                relinked.relativePath = detail.relativePath
                relinked.fileFingerprint = detail.fileFingerprint
                relinked.fileSizeBytes = detail.fileSizeBytes
                relinked.displayTitle = detail.displayTitle
                relinked.stageId = detail.stageId
                relinked.seriesId = detail.seriesId
                relinked.categoryKey = detail.categoryKey
                relinked.subLevel = detail.subLevel
                relinked.isMissing = false
                relinked.updatedAt = nowMs
                resultTracks.append(relinked)
                relinkedCount += 1
            } else {
                stillUnmatchedDetails.append(detail)
            }
        }

        // Pass 3: Unique fileSizeBytes relinking (only when both old & new have unique size > 0)
        unclaimedExisting = existingTracks.filter { !claimedExistingIds.contains($0.id) }
        let oldSizeCounts = Dictionary(grouping: unclaimedExisting.filter { $0.fileSizeBytes > 0 }, by: \.fileSizeBytes)
        let newSizeCounts = Dictionary(grouping: stillUnmatchedDetails.filter { $0.fileSizeBytes > 0 }, by: \.fileSizeBytes)

        var newlyAddedCount = 0
        for detail in stillUnmatchedDetails {
            if detail.fileSizeBytes > 0,
               let oldMatches = oldSizeCounts[detail.fileSizeBytes], oldMatches.count == 1,
               let newMatches = newSizeCounts[detail.fileSizeBytes], newMatches.count == 1,
               !claimedExistingIds.contains(oldMatches[0].id) {
                var relinked = oldMatches[0]
                claimedExistingIds.insert(relinked.id)

                relinked.relativePath = detail.relativePath
                relinked.fileFingerprint = detail.fileFingerprint
                relinked.fileSizeBytes = detail.fileSizeBytes
                relinked.displayTitle = detail.displayTitle
                relinked.stageId = detail.stageId
                relinked.seriesId = detail.seriesId
                relinked.categoryKey = detail.categoryKey
                relinked.subLevel = detail.subLevel
                relinked.isMissing = false
                relinked.updatedAt = nowMs
                resultTracks.append(relinked)
                relinkedCount += 1
            } else {
                let newTrack = TrackRecord(
                    id: EventIDGenerator.nextID(),
                    relativePath: detail.relativePath,
                    fileFingerprint: detail.fileFingerprint,
                    fileSizeBytes: detail.fileSizeBytes,
                    displayTitle: detail.displayTitle,
                    stageId: detail.stageId,
                    seriesId: detail.seriesId,
                    categoryKey: detail.categoryKey,
                    subLevel: detail.subLevel,
                    durationSec: 0,
                    isFavorite: false,
                    isRead: false,
                    isMissing: false,
                    cachedLocalPath: nil,
                    updatedAt: nowMs
                )
                resultTracks.append(newTrack)
                newlyAddedCount += 1
            }
        }

        // Pass 4: Remaining unclaimed existing tracks become soft-missing
        var missingCount = 0
        for var old in existingTracks where !claimedExistingIds.contains(old.id) {
            old.isMissing = true
            old.updatedAt = nowMs
            resultTracks.append(old)
            missingCount += 1
        }

        resultTracks.sort {
            $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }

        return ScanReconcileResult(
            tracks: resultTracks,
            newlyAddedCount: newlyAddedCount,
            relinkedCount: relinkedCount,
            missingCount: missingCount,
            ignoredCount: ignoredCount
        )
    }

    // MARK: - Group By Folder As 1 Book

    /// Groups tracks inside a series either 1-file = 1-book (`groupByFolder == false`)
    /// or merged by parent folder as 1 book (`groupByFolder == true`).
    public static func groupTracks(
        _ tracks: [TrackRecord],
        groupByFolder: Bool
    ) -> [TrackBookGroup] {
        let sortedTracks = tracks.sorted {
            $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }

        if !groupByFolder {
            return sortedTracks.map { track in
                TrackBookGroup(
                    id: track.id,
                    title: track.displayTitle,
                    stageId: track.stageId,
                    seriesId: track.seriesId,
                    categoryKey: track.categoryKey,
                    folderPath: track.folderPath,
                    tracks: [track],
                    isGroupedFolder: false
                )
            }
        }

        let grouped = Dictionary(grouping: sortedTracks) { $0.folderPath }
        let sortedFolderPaths = grouped.keys.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }

        return sortedFolderPaths.compactMap { folderPath in
            guard let folderTracks = grouped[folderPath], let first = folderTracks.first else {
                return nil
            }
            let folderName = extractFilename(from: folderPath)
            let groupTitle = folderName.isEmpty || folderName == "/" ? first.displayTitle : folderName
            return TrackBookGroup(
                id: "folder:\(first.seriesId):\(folderPath)",
                title: groupTitle,
                stageId: first.stageId,
                seriesId: first.seriesId,
                categoryKey: first.categoryKey,
                folderPath: folderPath,
                tracks: folderTracks,
                isGroupedFolder: true
            )
        }
    }

    // MARK: - Private Helpers

    private func bestFolderBinding(
        forDirectory dirPath: String,
        bindings: [FolderBinding]
    ) -> FolderBinding? {
        let normDir = Self.normalizePath(dirPath)
        var bestMatch: FolderBinding?
        var bestLen = -1

        for binding in bindings {
            let normBound = Self.normalizePath(binding.folderPath)
            let isMatch = (normDir == normBound)
                || (normBound == "/")
                || normDir.hasPrefix(normBound + "/")
            if isMatch && normBound.count > bestLen {
                bestMatch = binding
                bestLen = normBound.count
            }
        }
        return bestMatch
    }

    private func bestComparator(
        tierL: NASMatchTier, levelDepthL: Int, stageOrderL: Int, externalL: Bool,
        tierR: NASMatchTier, levelDepthR: Int, stageOrderR: Int, externalR: Bool
    ) -> Bool {
        if tierL != tierR {
            return tierL > tierR
        }
        if tierL == .seriesAndLevel && levelDepthL != levelDepthR {
            return levelDepthL > levelDepthR
        }
        if externalL != externalR {
            return !externalL
        }
        return stageOrderL < stageOrderR
    }

    private static func stableSlug(_ path: String, fallback: String) -> String {
        // FNV-1a 64-bit hash for deterministic cross-run series IDs for unmatched folders
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in path.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        let shortHash = String(format: "%08llx", hash & 0xFFFF_FFFF)
        let cleanFallback = fallback
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .prefix(16)
        return "\(cleanFallback)-\(shortHash)"
    }
}
