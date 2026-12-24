import Foundation
import XCTest
@testable import XiaoXiangTingCore

private final class MockBaiduTransport: HTTPTransport, @unchecked Sendable {
    var handler: @Sendable (URLRequest) throws -> (Data, Int)

    init(handler: @escaping @Sendable (URLRequest) throws -> (Data, Int)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (body, code) = try handler(request)
        let resp = HTTPURLResponse(
            url: request.url!,
            statusCode: code,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (body, resp)
    }
}

final class MultiSourceAndSyncTests: XCTestCase {

    // MARK: - 1. LocalLibraryManager Copy Import + Auto Matching + Extra Folder Grouping

    func testLocalImportCopiesToSandboxMatchesRoadmapAndSurvivesSourceDeletion() async throws {
        let seed = try TestFixtures.loadRoadmapSeed()
        let matcher = NASMatcher(seed: seed)

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("xxt-local-import-\(UUID().uuidString)", isDirectory: true)
        let sourceDir = tempRoot.appendingPathComponent("source", isDirectory: true)
        let sandboxDir = tempRoot.appendingPathComponent("sandbox", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // Create two folders: one matching roadmap ("Wow English") and one truly custom unmatched ("宝贝睡前故事")
        let wowDir = sourceDir.appendingPathComponent("Wow English/01 黄色", isDirectory: true)
        let customDir = sourceDir.appendingPathComponent("宝贝睡前故事", isDirectory: true)
        try FileManager.default.createDirectory(at: wowDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)

        let wowFile = wowDir.appendingPathComponent("01 Hello Maggie.mp3")
        let customFile = customDir.appendingPathComponent("01 Goodnight Moon.mp3")
        let ignoredFile = customDir.appendingPathComponent("01 Goodnight Moon 伴奏.mp3")
        try Data("fake-mp3-wow-content".utf8).write(to: wowFile)
        try Data("fake-mp3-custom-content".utf8).write(to: customFile)
        try Data("fake-mp3-bgm".utf8).write(to: ignoredFile)

        let manager = try LocalLibraryManager(libraryDirectory: sandboxDir)
        let result = await manager.importURLs(
            [sourceDir],
            matcher: matcher,
            existingTracks: []
        )

        XCTAssertEqual(result.importedTracks.count, 2)
        XCTAssertEqual(result.skippedCount, 1) // 伴奏 filtered out
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertGreaterThan(result.totalBytesCopied, 0)

        let wowTrack = try XCTUnwrap(result.importedTracks.first { $0.displayTitle == "01 Hello Maggie" })
        XCTAssertEqual(wowTrack.sourceKind, .local)
        XCTAssertEqual(wowTrack.stageId, "stage-1")
        XCTAssertEqual(wowTrack.seriesId, "r1-wow-s1-3")
        XCTAssertNotNil(wowTrack.localLibraryPath)

        let customTrack = try XCTUnwrap(result.importedTracks.first { $0.displayTitle == "01 Goodnight Moon" })
        XCTAssertEqual(customTrack.sourceKind, .local)
        XCTAssertEqual(customTrack.stageId, "stage-extra")
        XCTAssertTrue(customTrack.seriesId.hasPrefix("extra-folder-"))
        XCTAssertTrue(customTrack.folderPath.hasSuffix("/宝贝睡前故事"))

        // Delete original external folder — copied sandbox files must still exist!
        try FileManager.default.removeItem(at: sourceDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: manager.fileURL(forLocalLibraryPath: wowTrack.localLibraryPath!).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: manager.fileURL(forLocalLibraryPath: customTrack.localLibraryPath!).path))

        // Persist into EventStore and verify sourceKind & localLibraryPath round-trip
        let store = try EventStore.inMemory()
        try store.upsertTracks(result.importedTracks)
        let loaded = try store.allTracks()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertTrue(loaded.allSatisfy { $0.sourceKind == .local && $0.localLibraryPath != nil })

        // Deleting demo tracks does NOT delete local tracks
        try store.deleteTracks(sourceKind: .demo)
        XCTAssertEqual(try store.allTracks().count, 2)
    }

    // MARK: - 2. ICloudEventSyncService Two-Device Zero-Conflict Merge

    func testICloudEventSyncMergesTwoDevicesWithoutConflict() async throws {
        let sharedContainer = FileManager.default.temporaryDirectory
            .appendingPathComponent("xxt-icloud-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: sharedContainer) }

        let phoneStore = try EventStore.inMemory()
        let ipadStore = try EventStore.inMemory()

        // Phone logs companion reading
        let phoneEvent = EventRecord(
            deviceId: "iphone-mom",
            logicalDate: "2026-12-24",
            createdAt: 1_766_550_000_000,
            payload: .companionLogged(CompanionLoggedPayload(
                stageId: "stage-1",
                seriesId: "r1-guli-1",
                categoryKey: .storybook,
                durationMin: 15,
                isCustom: false,
                title: "古力小超人"
            ))
        )
        try phoneStore.appendEvent(phoneEvent)

        // iPad logs audio listening
        let ipadEvent = EventRecord(
            deviceId: "ipad-kid",
            logicalDate: "2026-12-24",
            createdAt: 1_766_550_600_000,
            payload: .trackListened(TrackListenedPayload(
                trackId: "w1-01",
                stageId: "stage-1",
                seriesId: "r1-wow-s1-3",
                effectiveSec: 600,
                completionRatio: 0.95,
                sourceType: .daily
            ))
        )
        try ipadStore.appendEvent(ipadEvent)

        let phoneSync = ICloudEventSyncService(eventStore: phoneStore, deviceId: "iphone-mom", overrideRootURL: sharedContainer)
        let ipadSync = ICloudEventSyncService(eventStore: ipadStore, deviceId: "ipad-kid", overrideRootURL: sharedContainer)

        XCTAssertTrue(phoneSync.availability().isAvailable)

        let r1 = try await phoneSync.sync()
        XCTAssertEqual(r1.uploadedEventCount, 1)

        let r2 = try await ipadSync.sync()
        XCTAssertEqual(r2.uploadedEventCount, 1)
        XCTAssertEqual(r2.mergedNewEventCount, 1)

        let r3 = try await phoneSync.sync()
        XCTAssertEqual(r3.mergedNewEventCount, 1)

        // Both devices now have identical merged daily totals: 10m audio + 15m companion = 25m!
        let phoneStats = try XCTUnwrap(phoneStore.dailyStats(logicalDate: "2026-12-24"))
        let ipadStats = try XCTUnwrap(ipadStore.dailyStats(logicalDate: "2026-12-24"))
        XCTAssertEqual(phoneStats.audioSec, 600)
        XCTAssertEqual(phoneStats.manualMin, 15)
        XCTAssertEqual(ipadStats.audioSec, 600)
        XCTAssertEqual(ipadStats.manualMin, 15)
        XCTAssertTrue(phoneStats.qualified)
    }

    // MARK: - 3. BaiduPanClient OAuth, API Parsing & Multi-Source Reconciliation

    func testBaiduPanOAuthParsingAPIsAndReconciliation() async throws {
        // OAuth URL & fragment callback parsing
        let authURL = try XCTUnwrap(BaiduPanClient.authorizationURL(appKey: "test_app_key_123"))
        XCTAssertTrue(authURL.absoluteString.contains("client_id=test_app_key_123"))
        XCTAssertTrue(authURL.absoluteString.contains("scope=basic,netdisk"))

        let callback = URL(string: "xiaoxiangting://oauth/baidu#access_token=abc123token&expires_in=2592000&scope=basic,netdisk&state=xyz")!
        let oauth = try BaiduPanClient.parseOAuthCallback(url: callback)
        XCTAssertEqual(oauth.accessToken, "abc123token")
        XCTAssertEqual(oauth.expiresIn, 2_592_000)

        // Mock Baidu OpenAPI endpoints
        let transport = MockBaiduTransport { req in
            let urlStr = req.url?.absoluteString ?? ""
            if urlStr.contains("method=uinfo") {
                let json = #"{"errno":0,"uk":123456,"baidu_name":"mom_demo","netdisk_name":"小象妈妈","vip_type":2}"#
                return (Data(json.utf8), 200)
            }
            if urlStr.contains("method=listall") {
                let json = """
                {
                  "errno": 0,
                  "has_more": 0,
                  "cursor": 2,
                  "list": [
                    {"fs_id": 9001, "path": "/英语启蒙/Wow English/01 Hello.mp3", "server_filename": "01 Hello.mp3", "size": 3200000, "isdir": 0},
                    {"fs_id": 9002, "path": "/英语启蒙/随机绘本/Story 01.mp3", "server_filename": "Story 01.mp3", "size": 2100000, "isdir": 0}
                  ]
                }
                """
                return (Data(json.utf8), 200)
            }
            if urlStr.contains("method=filemetas") {
                let json = #"{"errno":0,"list":[{"fs_id":9001,"dlink":"https://d.pcs.baidu.com/file/test?fid=9001"}]}"#
                return (Data(json.utf8), 200)
            }
            return (Data("{}".utf8), 404)
        }

        let client = BaiduPanClient(transport: transport)
        let uinfo = try await client.fetchUserInfo(accessToken: "abc123token")
        XCTAssertEqual(uinfo.displayName, "小象妈妈")
        XCTAssertTrue(uinfo.isVIP)

        let scanned = try await client.scanAudioRecursively(rootPath: "/英语启蒙", accessToken: "abc123token")
        XCTAssertEqual(scanned.count, 2)

        let dlink = try await client.resolveDownloadLink(fsId: 9001, accessToken: "abc123token")
        XCTAssertTrue(dlink.url.absoluteString.contains("access_token=abc123token"))
        XCTAssertEqual(dlink.headers["User-Agent"], "pan.baidu.com")

        // Reconcile into roadmap tracks without touching existing local tracks
        let seed = try TestFixtures.loadRoadmapSeed()
        let matcher = NASMatcher(seed: seed)
        let existingLocal = TrackRecord(
            id: "local-1",
            relativePath: "/本地导入/小猪佩奇/01.mp3",
            fileFingerprint: "01.mp3:100",
            fileSizeBytes: 100,
            displayTitle: "01",
            stageId: "stage-extra",
            seriesId: "extra-folder-peppa",
            categoryKey: .explore,
            sourceKind: .local,
            localLibraryPath: "local-1.mp3"
        )
        let reconciled = BaiduPanClient.reconcileScan(
            existingTracks: [existingLocal],
            baiduItems: scanned,
            matcher: matcher
        )
        XCTAssertEqual(reconciled.tracks.count, 2)
        XCTAssertTrue(reconciled.tracks.allSatisfy { $0.sourceKind == .baiduPan && $0.remoteFileId != nil })
        let wowBaidu = try XCTUnwrap(reconciled.tracks.first { $0.remoteFileId == "9001" })
        XCTAssertEqual(wowBaidu.seriesId, "r1-wow-s1-3")
    }

    // MARK: - 4. AppSettings Backward Compatibility

    func testLegacyAppSettingsJSONDecodesCleanlyWithNewDefaults() throws {
        let legacyJSON = """
        {
          "activeStageId": "stage-2",
          "appearancePreference": "morning",
          "webdavLanBaseURL": "http://192.168.1.10:5005",
          "webdavRootPath": "/英语",
          "webdavSyncEnabled": true,
          "cacheQuotaBytes": 1073741824,
          "autoCacheWhilePlaying": true,
          "xiaoMusicEnabled": false,
          "xiaoMusicAutoSyncQueue": false,
          "reduceTransparency": false,
          "deviceId": "ios-legacy",
          "profileId": "default",
          "onboardingCompleted": true,
          "maxDailyReviewBooks": 8,
          "maxDailyReviewMinutes": 25,
          "rolloverHour": 4
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.activeStageId, "stage-2")
        XCTAssertEqual(decoded.syncMode, .webdav)
        XCTAssertFalse(decoded.companionOnlyMode)
        XCTAssertFalse(decoded.baiduPanConnected)
        XCTAssertEqual(decoded.baiduPanRootPath, "/英语启蒙")
    }
}
