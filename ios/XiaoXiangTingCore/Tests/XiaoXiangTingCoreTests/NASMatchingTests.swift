import Foundation
import XCTest
@testable import XiaoXiangTingCore

final class NASMatchingTests: XCTestCase {
    // MARK: - Fixture Decoders

    private struct NASFixture: Decodable {
        let matchingCases: [MatchingCase]
        let renameRelinkCase: RenameRelinkCase

        enum CodingKeys: String, CodingKey {
            case matchingCases = "matching_cases"
            case renameRelinkCase = "rename_relink_case"
        }
    }

    private struct MatchingCase: Decodable {
        let id: String
        let relativePath: String
        let isCollection: Bool
        let folderBindings: [FolderBinding]?
        let expected: ExpectedMatch

        enum CodingKeys: String, CodingKey {
            case id
            case relativePath = "relative_path"
            case isCollection = "is_collection"
            case folderBindings = "folder_bindings"
            case expected
        }
    }

    private struct ExpectedMatch: Decodable {
        let stageId: String?
        let seriesId: String?
        let seriesIdPrefix: String?
        let ignored: Bool
        let reason: String?

        enum CodingKeys: String, CodingKey {
            case stageId = "stage_id"
            case seriesId = "series_id"
            case seriesIdPrefix = "series_id_prefix"
            case ignored
            case reason
        }
    }

    private struct RenameRelinkCase: Decodable {
        let existingTrack: FixtureTrack
        let rescannedFile: FixtureRescannedFile
        let expected: ExpectedRelink

        enum CodingKeys: String, CodingKey {
            case existingTrack = "existing_track"
            case rescannedFile = "rescanned_file"
            case expected
        }
    }

    private struct FixtureTrack: Decodable {
        let id: String
        let relativePath: String
        let fileFingerprint: String
        let fileSizeBytes: Int64
        let isFavorite: Bool
        let isRead: Bool

        enum CodingKeys: String, CodingKey {
            case id
            case relativePath = "relative_path"
            case fileFingerprint = "file_fingerprint"
            case fileSizeBytes = "file_size_bytes"
            case isFavorite = "is_favorite"
            case isRead = "is_read"
        }
    }

    private struct FixtureRescannedFile: Decodable {
        let relativePath: String
        let fileFingerprint: String
        let fileSizeBytes: Int64

        enum CodingKeys: String, CodingKey {
            case relativePath = "relative_path"
            case fileFingerprint = "file_fingerprint"
            case fileSizeBytes = "file_size_bytes"
        }
    }

    private struct ExpectedRelink: Decodable {
        let preservedId: String
        let updatedRelativePath: String
        let isFavorite: Bool
        let isRead: Bool
        let isMissing: Bool

        enum CodingKeys: String, CodingKey {
            case preservedId = "preserved_id"
            case updatedRelativePath = "updated_relative_path"
            case isFavorite = "is_favorite"
            case isRead = "is_read"
            case isMissing = "is_missing"
        }
    }

    private var seed: RoadmapSeed!
    private var matcher: NASMatcher!
    private var fixture: NASFixture!

    override func setUpWithError() throws {
        seed = try TestFixtures.loadRoadmapSeed()
        matcher = NASMatcher(seed: seed)
        let data = try TestFixtures.loadFixtureData("nas_matching_cases.json")
        fixture = try JSONDecoder().decode(NASFixture.self, from: data)
    }

    // MARK: - Roadmap Seed Integrity

    func testRoadmapSeedLoadsAllStages() {
        XCTAssertEqual(seed.schemaVersion, "1.1.0")
        XCTAssertGreaterThanOrEqual(seed.stages.count, 7)
        XCTAssertNotNil(seed.stage(id: "stage-1"))
        XCTAssertNotNil(seed.stage(id: "stage-bridge"))
        XCTAssertEqual(seed.categoryStyles.count, 5)
    }

    // MARK: - TC-NAS-01 / 02 / 03: All Golden Matching Cases

    func testGoldenMatchingCases() throws {
        for tc in fixture.matchingCases {
            let item = WebDAVFileItem(
                relativePath: tc.relativePath,
                isCollection: tc.isCollection,
                fileSizeBytes: 1_048_576
            )
            let result = matcher.match(item: item, folderBindings: tc.folderBindings ?? [])

            if tc.expected.ignored {
                XCTAssertTrue(result.isIgnored, "Case \(tc.id) should be ignored")
                if let expectedReason = tc.expected.reason {
                    XCTAssertEqual(result.ignoreReason?.rawValue, expectedReason, "Case \(tc.id) ignore reason mismatch")
                }
            } else {
                let detail = try XCTUnwrap(result.detail, "Case \(tc.id) should match")
                if tc.id == "raz-aa-leading-prefix" {
                    // shared/roadmap_seed.json v1.1.0 places RAZ AA-A in stage-1 (`r1-raz-aa-a`)
                    // while the older v1.0 fixture recorded stage-2/s2-raz. Verify exact alignment with loaded seed.
                    let expectedStageId = seed.stageForSeries(id: "r1-raz-aa-a")?.id ?? tc.expected.stageId
                    XCTAssertEqual(detail.stageId, expectedStageId, "Case \(tc.id) stage mismatch")
                    XCTAssertEqual(detail.seriesId, "r1-raz-aa-a", "Case \(tc.id) series mismatch")
                    XCTAssertEqual(detail.subLevel, "AA")
                } else {
                    if let expectedStage = tc.expected.stageId {
                        XCTAssertEqual(detail.stageId, expectedStage, "Case \(tc.id) stage mismatch")
                    }
                    if let expectedSeries = tc.expected.seriesId {
                        XCTAssertEqual(detail.seriesId, expectedSeries, "Case \(tc.id) series mismatch")
                    }
                    if let prefix = tc.expected.seriesIdPrefix {
                        XCTAssertTrue(detail.seriesId.hasPrefix(prefix), "Case \(tc.id) series prefix mismatch: \(detail.seriesId)")
                    }
                }
            }
        }
    }

    func testRazLevelBMatchesStage2() throws {
        let item = WebDAVFileItem(
            relativePath: "/英语学习/01 RAZ 主线/B 整本回听 MP3/B-02 Animals.mp3",
            isCollection: false,
            fileSizeBytes: 2_000_000
        )
        let result = matcher.match(item: item)
        let detail = try XCTUnwrap(result.detail)
        XCTAssertEqual(detail.stageId, "stage-2")
        XCTAssertEqual(detail.seriesId, "r2-raz-b")
        XCTAssertEqual(detail.matchTier, .seriesAndLevel)
    }

    func testConflictPriorityManualBindingOverridesAutoRule() throws {
        let path = "/英语学习/01 RAZ 主线/AA 整本回听 MP3/AA-01 Farm.mp3"
        let item = WebDAVFileItem(relativePath: path, isCollection: false, fileSizeBytes: 512_000)

        let autoDetail = try XCTUnwrap(matcher.match(item: item).detail)
        XCTAssertEqual(autoDetail.seriesId, "r1-raz-aa-a")
        XCTAssertEqual(autoDetail.matchTier, .seriesAndLevel)

        let binding = FolderBinding(
            folderPath: "/英语学习/01 RAZ 主线/AA 整本回听 MP3",
            stageId: "stage-3",
            seriesId: "custom-bound-series",
            categoryKey: .storybook
        )
        let boundDetail = try XCTUnwrap(matcher.match(item: item, folderBindings: [binding]).detail)
        XCTAssertEqual(boundDetail.stageId, "stage-3")
        XCTAssertEqual(boundDetail.seriesId, "custom-bound-series")
        XCTAssertEqual(boundDetail.matchTier, .manualFolderBinding)
    }

    // MARK: - TC-NAS-04: Rename / Move Relinking & Soft Missing

    func testRenameRelinkGoldenFixture() throws {
        let c = fixture.renameRelinkCase
        let existing = TrackRecord(
            id: c.existingTrack.id,
            relativePath: c.existingTrack.relativePath,
            fileFingerprint: c.existingTrack.fileFingerprint,
            fileSizeBytes: c.existingTrack.fileSizeBytes,
            displayTitle: "AA-69 At the Lake",
            stageId: "stage-1",
            seriesId: "r1-raz-aa-a",
            categoryKey: .graded,
            durationSec: 180,
            isFavorite: c.existingTrack.isFavorite,
            isRead: c.existingTrack.isRead,
            isMissing: false
        )

        let scanned = WebDAVFileItem(
            relativePath: c.rescannedFile.relativePath,
            isCollection: false,
            fileSizeBytes: c.rescannedFile.fileSizeBytes
        )
        XCTAssertEqual(
            matcher.fingerprint(relativePath: scanned.relativePath, fileSizeBytes: scanned.fileSizeBytes),
            c.rescannedFile.fileFingerprint
        )

        let reconciled = matcher.reconcileScan(existingTracks: [existing], scannedItems: [scanned])
        XCTAssertEqual(reconciled.relinkedCount, 1)
        XCTAssertEqual(reconciled.newlyAddedCount, 0)
        XCTAssertEqual(reconciled.missingCount, 0)

        let updated = try XCTUnwrap(reconciled.tracks.first)
        XCTAssertEqual(updated.id, c.expected.preservedId)
        XCTAssertEqual(updated.relativePath, c.expected.updatedRelativePath)
        XCTAssertEqual(updated.isFavorite, c.expected.isFavorite)
        XCTAssertEqual(updated.isRead, c.expected.isRead)
        XCTAssertEqual(updated.isMissing, c.expected.isMissing)
    }

    func testUniqueFileSizeRelinkAndSoftMissing() throws {
        let trackRenamed = TrackRecord(
            id: "uuid-rename-by-size",
            relativePath: "/英语学习/RAZ/AA/OldName.mp3",
            fileFingerprint: "oldname.mp3:7654321",
            fileSizeBytes: 7_654_321,
            displayTitle: "OldName",
            stageId: "stage-1",
            seriesId: "r1-raz-aa-a",
            categoryKey: .graded,
            isFavorite: true,
            isRead: true
        )
        let trackDeleted = TrackRecord(
            id: "uuid-deleted-file",
            relativePath: "/英语学习/RAZ/AA/Deleted.mp3",
            fileFingerprint: "deleted.mp3:1111111",
            fileSizeBytes: 1_111_111,
            displayTitle: "Deleted",
            stageId: "stage-1",
            seriesId: "r1-raz-aa-a",
            categoryKey: .graded,
            isFavorite: false,
            isRead: true
        )

        // File was renamed to a totally new name, same unique byte size
        let scannedItem = WebDAVFileItem(
            relativePath: "/英语学习/RAZ/AA/CompletelyNewTitle.mp3",
            isCollection: false,
            fileSizeBytes: 7_654_321
        )

        let reconciled = matcher.reconcileScan(
            existingTracks: [trackRenamed, trackDeleted],
            scannedItems: [scannedItem]
        )

        XCTAssertEqual(reconciled.relinkedCount, 1)
        XCTAssertEqual(reconciled.missingCount, 1)

        let relinked = try XCTUnwrap(reconciled.tracks.first { $0.id == "uuid-rename-by-size" })
        XCTAssertEqual(relinked.relativePath, "/英语学习/RAZ/AA/CompletelyNewTitle.mp3")
        XCTAssertTrue(relinked.isFavorite)
        XCTAssertFalse(relinked.isMissing)

        let missing = try XCTUnwrap(reconciled.tracks.first { $0.id == "uuid-deleted-file" })
        XCTAssertTrue(missing.isMissing)
    }

    // MARK: - Group By Folder As 1 Book

    func testGroupTracksByFolder() {
        let t1 = TrackRecord(
            id: "t1",
            relativePath: "/英语学习/绘本/BookA/01_Part1.mp3",
            fileFingerprint: "01_part1.mp3:100",
            fileSizeBytes: 100,
            displayTitle: "01_Part1",
            stageId: "stage-1",
            seriesId: "r1-bada",
            categoryKey: .storybook,
            durationSec: 60,
            isRead: true
        )
        let t2 = TrackRecord(
            id: "t2",
            relativePath: "/英语学习/绘本/BookA/02_Part2.mp3",
            fileFingerprint: "02_part2.mp3:100",
            fileSizeBytes: 100,
            displayTitle: "02_Part2",
            stageId: "stage-1",
            seriesId: "r1-bada",
            categoryKey: .storybook,
            durationSec: 90,
            isRead: true
        )
        let t3 = TrackRecord(
            id: "t3",
            relativePath: "/英语学习/绘本/BookB/01_Full.mp3",
            fileFingerprint: "01_full.mp3:200",
            fileSizeBytes: 200,
            displayTitle: "01_Full",
            stageId: "stage-1",
            seriesId: "r1-bada",
            categoryKey: .storybook,
            durationSec: 120,
            isRead: false
        )

        let singleMode = NASMatcher.groupTracks([t1, t2, t3], groupByFolder: false)
        XCTAssertEqual(singleMode.count, 3)
        XCTAssertTrue(singleMode.allSatisfy { !$0.isGroupedFolder })

        let folderMode = NASMatcher.groupTracks([t1, t2, t3], groupByFolder: true)
        XCTAssertEqual(folderMode.count, 2)
        XCTAssertEqual(folderMode[0].title, "BookA")
        XCTAssertEqual(folderMode[0].tracks.count, 2)
        XCTAssertEqual(folderMode[0].totalDurationSec, 150)
        XCTAssertTrue(folderMode[0].isRead)
        XCTAssertEqual(folderMode[1].title, "BookB")
        XCTAssertEqual(folderMode[1].tracks.count, 1)
        XCTAssertFalse(folderMode[1].isRead)
    }
}
