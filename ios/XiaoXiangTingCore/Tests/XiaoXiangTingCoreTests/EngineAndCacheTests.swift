import Foundation
import XCTest
@testable import XiaoXiangTingCore

// MARK: - Mock HTTP Transport & Prober

private final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: (URLRequest) throws -> (Data, HTTPURLResponse)
    private(set) var requests: [URLRequest] = []

    init(handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        record(request)
        return try handler(request)
    }

    private func record(_ request: URLRequest) {
        lock.withLock {
            requests.append(request)
        }
    }
}

private final class MockEndpointProber: EndpointProbing, @unchecked Sendable {
    private let lock = NSLock()
    var reachableHosts: Set<String>
    private(set) var probedURLs: [URL] = []

    init(reachableHosts: Set<String>) {
        self.reachableHosts = reachableHosts
    }

    func setReachable(_ hosts: Set<String>) {
        lock.lock()
        reachableHosts = hosts
        lock.unlock()
    }

    func probedHistory() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return probedURLs
    }

    func probe(
        baseURL: URL,
        rootPath: String,
        username: String?,
        password: String?,
        timeout: TimeInterval
    ) async -> Bool {
        checkHost(baseURL)
    }

    private func checkHost(_ baseURL: URL) -> Bool {
        lock.withLock {
            probedURLs.append(baseURL)
            return reachableHosts.contains(baseURL.host ?? "")
        }
    }
}

// MARK: - Engine & Cache Tests

final class EngineAndCacheTests: XCTestCase {
    private func makeTempDir(_ label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xxt-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeTrack(id: String, seriesId: String = "r1-raz-aa-a", path: String? = nil, durationSec: Int = 180) -> TrackRecord {
        let p = path ?? "/英语学习/\(seriesId)/\(id).mp3"
        return TrackRecord(
            id: id,
            relativePath: p,
            fileFingerprint: "\(id).mp3:1000",
            fileSizeBytes: 1000,
            displayTitle: id,
            stageId: "stage-1",
            seriesId: seriesId,
            categoryKey: .graded,
            durationSec: durationSec
        )
    }

    // MARK: - TC-CACHE-01: OfflineCacheManager LRU Eviction & 3-Tier Pin Protection

    func testOfflineCacheLRUEvictionProtectsQueueAndSeriesPins() throws {
        let store = try EventStore.inMemory()
        let cacheDir = try makeTempDir("cache-lru")
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        // Quota = 500 bytes (scaled analog of 500MB scenario in TC-CACHE-01)
        let manager = try OfflineCacheManager(eventStore: store, cacheDirectory: cacheDir, quotaBytes: 500)

        let queueTrack = makeTrack(id: "queue-1", seriesId: "r1-wow-s1-3")
        let seriesTrack = makeTrack(id: "series-1", seriesId: "r1-raz-aa-a")
        let autoOld = makeTrack(id: "auto-old", seriesId: "r1-bada")
        let autoMid = makeTrack(id: "auto-mid", seriesId: "r1-bada")
        let autoNew = makeTrack(id: "auto-new", seriesId: "r1-bada")
        try store.upsertTracks([queueTrack, seriesTrack, autoOld, autoMid, autoNew])

        // 120B pinned to queue, 100B pinned to series, 3 x 120B auto-cached (total = 580B > 500B quota)
        try manager.cacheData(Data(repeating: 1, count: 120), for: queueTrack, pinLevel: .queue, accessedAt: 100, enforceQuota: false)
        try manager.cacheData(Data(repeating: 2, count: 100), for: seriesTrack, pinLevel: .series, accessedAt: 110, enforceQuota: false)
        try manager.cacheData(Data(repeating: 3, count: 120), for: autoOld, pinLevel: .auto, accessedAt: 200, enforceQuota: false)
        try manager.cacheData(Data(repeating: 4, count: 120), for: autoMid, pinLevel: .auto, accessedAt: 300, enforceQuota: false)
        try manager.cacheData(Data(repeating: 5, count: 120), for: autoNew, pinLevel: .auto, accessedAt: 400, enforceQuota: true)

        // Oldest auto track (`auto-old`) should be evicted so total becomes 460B <= 500B.
        // Pinned `queue-1` (accessedAt 100) and `series-1` (accessedAt 110) must NEVER be evicted despite older timestamps!
        XCTAssertTrue(try manager.isTrackCached("queue-1"))
        XCTAssertTrue(try manager.isTrackCached("series-1"))
        XCTAssertFalse(try manager.isTrackCached("auto-old"))
        XCTAssertTrue(try manager.isTrackCached("auto-mid"))
        XCTAssertTrue(try manager.isTrackCached("auto-new"))

        // Verify 3-color segmented stats
        let stats = try manager.storageStats()
        XCTAssertEqual(stats.queueBytes, 120)
        XCTAssertEqual(stats.seriesBytes, 100)
        XCTAssertEqual(stats.autoBytes, 240)
        XCTAssertEqual(stats.totalBytes, 460)
        XCTAssertEqual(stats.entryCount, 4)

        // Lower quota to 300B -> remaining auto entries evicted, pinned queue + series (220B) remain protected
        let report = try manager.setQuotaBytes(300, evictImmediately: true)
        XCTAssertEqual(report.evictedTrackIds, ["auto-mid", "auto-new"])
        XCTAssertEqual(report.remainingBytes, 220)
        XCTAssertTrue(try manager.isTrackCached("queue-1"))
        XCTAssertTrue(try manager.isTrackCached("series-1"))

        // Series summaries & clear
        let summaries = try manager.cachedSeriesSummaries(allTracks: [queueTrack, seriesTrack, autoOld, autoMid, autoNew])
        XCTAssertEqual(summaries.count, 2)

        try manager.clearSeriesCache(seriesId: "r1-raz-aa-a", tracks: [seriesTrack])
        XCTAssertFalse(try manager.isTrackCached("series-1"))
        XCTAssertTrue(try manager.isTrackCached("queue-1"))

        try manager.clearAllCache()
        XCTAssertEqual(try manager.storageStats().totalBytes, 0)
    }

    func testOfflineCacheBatchQueueCachingAndStaleDemotion() async throws {
        let store = try EventStore.inMemory()
        let cacheDir = try makeTempDir("cache-batch")
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let manager = try OfflineCacheManager(eventStore: store, cacheDirectory: cacheDir, quotaBytes: 10_000)

        let staleQueueTrack = makeTrack(id: "stale-q", seriesId: "r1-wow-s1-3")
        let today1 = makeTrack(id: "today-1", seriesId: "r1-raz-aa-a")
        let today2 = makeTrack(id: "today-2", seriesId: "r1-raz-aa-a")
        try store.upsertTracks([staleQueueTrack, today1, today2])

        // Previously pinned to queue
        try manager.cacheData(Data(repeating: 9, count: 64), for: staleQueueTrack, pinLevel: .queue)

        let transport = MockHTTPTransport { request in
            let url = request.url!
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(repeating: 7, count: 256), http)
        }
        let client = WebDAVClient(baseURL: URL(string: "http://nas.local:5005")!, transport: transport)

        let progress = await manager.cacheTodayQueue([today1, today2], using: client, demoteStaleQueuePins: true)
        XCTAssertTrue(progress.isFinished)
        XCTAssertFalse(progress.isCancelled)
        XCTAssertEqual(progress.completedCount, 2)
        XCTAssertEqual(progress.failedTrackIds, [])
        XCTAssertEqual(progress.bytesDownloaded, 512)

        // Stale queue pin was demoted to .auto, new queue tracks are .queue
        XCTAssertEqual(try store.cacheEntry(trackId: "stale-q")?.pinLevel, .auto)
        XCTAssertEqual(try store.cacheEntry(trackId: "today-1")?.pinLevel, .queue)
        XCTAssertEqual(try store.cacheEntry(trackId: "today-2")?.pinLevel, .queue)
    }

    // MARK: - WebDAV XML Parser & UTF-8 Percent Encoding

    func testWebDAVXMLParserHandlesMP3CollectionsAndChinesePaths() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/%E8%8B%B1%E8%AF%AD%E5%AD%A6%E4%B9%A0/03.Wow%20English.MP3/</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype><D:collection/></D:resourcetype>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/%E8%8B%B1%E8%AF%AD%E5%AD%A6%E4%B9%A0/03.Wow%20English.MP3/01_Story.mp3</D:href>
            <D:propstat>
              <D:prop>
                <D:resourcetype/>
                <D:getcontentlength>4123456</D:getcontentlength>
                <D:getetag>"abc123"</D:getetag>
              </D:prop>
              <D:status>HTTP/1.1 200 OK</D:status>
            </D:propstat>
          </D:response>
        </D:multistatus>
        """

        let resources = try WebDAVXMLParser.parseMultistatus(
            data: Data(xml.utf8),
            baseURLPathPrefix: "/dav"
        )
        XCTAssertEqual(resources.count, 2)

        let dir = resources[0]
        XCTAssertTrue(dir.isCollection)
        XCTAssertEqual(dir.relativePath, "/英语学习/03.Wow English.MP3")

        let file = resources[1]
        XCTAssertFalse(file.isCollection)
        XCTAssertEqual(file.relativePath, "/英语学习/03.Wow English.MP3/01_Story.mp3")
        XCTAssertEqual(file.contentLength, 4_123_456)
        XCTAssertEqual(file.etag, "\"abc123\"")

        // Verify URL encoding round-trip for Chinese + spaces
        let client = WebDAVClient(baseURL: URL(string: "http://192.168.1.10:5005/dav")!)
        let encodedURL = try client.resourceURL(for: "/英语学习/01 RAZ 主线/AA-69 At the Lake.mp3")
        XCTAssertTrue(encodedURL.absoluteString.contains("%E8%8B%B1%E8%AF%AD%E5%AD%A6%E4%B9%A0"))
        XCTAssertTrue(encodedURL.absoluteString.contains("AA-69%20At%20the%20Lake.mp3"))
    }

    // MARK: - TC-NAS-05: EndpointResolver LAN 1.5s -> WAN -> Offline Switching

    func testEndpointResolverLanWanOfflineTransitions() async throws {
        let lanURL = URL(string: "http://192.168.1.50:5005")!
        let wanURL = URL(string: "https://nas.example.com:5006")!
        let config = EndpointConfiguration(lanBaseURL: lanURL, wanBaseURL: wanURL, rootPath: "/英语学习")
        let prober = MockEndpointProber(reachableHosts: ["192.168.1.50", "nas.example.com"])
        let resolver = EndpointResolver(configuration: config, prober: prober)

        final class ModeRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [NetworkEndpointMode] = []
            func append(_ mode: NetworkEndpointMode) {
                lock.withLock { items.append(mode) }
            }
            func snapshot() -> [NetworkEndpointMode] {
                lock.withLock { items }
            }
        }
        let recorder = ModeRecorder()
        _ = await resolver.addEndpointChangeListener { endpoint in
            recorder.append(endpoint.mode)
        }

        // 1. Wi-Fi with LAN reachable -> picks LAN immediately
        let r1 = await resolver.resolveNow(interfaceOverride: .wifi)
        XCTAssertEqual(r1.mode, .lan)
        XCTAssertEqual(r1.activeBaseURL, lanURL)

        // 2. Switch to cellular (5G) -> skips LAN, goes straight to WAN
        let r2 = await resolver.resolveNow(interfaceOverride: .cellular)
        XCTAssertEqual(r2.mode, .wan)
        XCTAssertEqual(r2.activeBaseURL, wanURL)

        // 3. Wi-Fi with LAN down, WAN up -> falls back to WAN
        prober.setReachable(["nas.example.com"])
        let r3 = await resolver.resolveNow(interfaceOverride: .wifi)
        XCTAssertEqual(r3.mode, .wan)

        // 4. Both LAN and WAN down -> smooth offline downgrade
        prober.setReachable([])
        let r4 = await resolver.resolveNow(interfaceOverride: .wifi)
        XCTAssertEqual(r4.mode, .offline)
        XCTAssertNil(r4.activeBaseURL)

        XCTAssertEqual(recorder.snapshot(), [.lan, .wan, .offline])
    }

    // MARK: - EventSyncService Bidirectional Push + Pull Over Mock WebDAV

    func testEventSyncServicePushAndPullCrossDevice() async throws {
        let store = try EventStore.inMemory()
        let localEvent = EventRecord(
            eventId: "0193f1c0-0001-7000-8000-000000000001",
            deviceId: "iphone-dad",
            logicalDate: "2026-12-23",
            createdAt: 1_766_500_000_000,
            payload: .trackListened(
                TrackListenedPayload(
                    trackId: "t-local",
                    stageId: "stage-1",
                    seriesId: "r1-wow-s1-3",
                    effectiveSec: 360,
                    completionRatio: 0.9,
                    sourceType: .daily,
                    deviceMode: .local
                )
            )
        )
        try store.appendEvent(localEvent)

        let remoteEvent = EventRecord(
            eventId: "0193f1c0-0002-7000-8000-000000000002",
            deviceId: "android-mom",
            logicalDate: "2026-12-23",
            createdAt: 1_766_500_060_000,
            payload: .companionLogged(
                CompanionLoggedPayload(
                    stageId: "stage-1",
                    seriesId: nil,
                    categoryKey: .storybook,
                    durationMin: 8,
                    isCustom: true,
                    title: "睡前绘本"
                )
            )
        )
        let remoteJSONL = try EventJSONLCodec.encodeLine(remoteEvent) + "\n"

        // Simple in-memory mock WebDAV storage
        final class FakeDAVState: @unchecked Sendable {
            let lock = NSLock()
            var files: [String: Data] = [:]
            var dirs: Set<String> = ["/", "/.xiaoxiangting", "/.xiaoxiangting/devices", "/.xiaoxiangting/devices/android-mom"]
        }
        let state = FakeDAVState()
        state.files["/.xiaoxiangting/devices/android-mom/events-2026-12.jsonl"] = Data(remoteJSONL.utf8)

        let transport = MockHTTPTransport { req in
            let url = req.url!
            let path = NASMatcher.normalizePath(url.path.removingPercentEncoding ?? url.path)
            let method = (req.httpMethod ?? "GET").uppercased()

            state.lock.lock()
            defer { state.lock.unlock() }

            switch method {
            case "MKCOL":
                state.dirs.insert(path)
                let resp = HTTPURLResponse(url: url, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (Data(), resp)

            case "PUT":
                state.files[path] = req.httpBody ?? Data()
                let parent = NASMatcher.extractDirectoryPath(from: path)
                state.dirs.insert(parent)
                let resp = HTTPURLResponse(url: url, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (Data(), resp)

            case "GET":
                if let data = state.files[path] {
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                    return (data, resp)
                }
                let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (Data(), resp)

            case "PROPFIND":
                var items: [(String, Bool, Int)] = []
                if state.dirs.contains(path) {
                    items.append((path + "/", true, 0))
                    let prefix = path == "/" ? "/" : path + "/"
                    for d in state.dirs where d != path && d.hasPrefix(prefix) {
                        let rest = String(d.dropFirst(prefix.count))
                        if !rest.contains("/") {
                            items.append((d + "/", true, 0))
                        }
                    }
                    for (f, data) in state.files where f.hasPrefix(prefix) {
                        let rest = String(f.dropFirst(prefix.count))
                        if !rest.contains("/") {
                            items.append((f, false, data.count))
                        }
                    }
                } else {
                    let resp = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!
                    return (Data(), resp)
                }

                let responsesXML = items.map { (p, isDir, len) in
                    """
                    <D:response>
                      <D:href>\(p)</D:href>
                      <D:propstat>
                        <D:prop>
                          <D:resourcetype>\(isDir ? "<D:collection/>" : "")</D:resourcetype>
                          <D:getcontentlength>\(len)</D:getcontentlength>
                        </D:prop>
                        <D:status>HTTP/1.1 200 OK</D:status>
                      </D:propstat>
                    </D:response>
                    """
                }.joined()
                let xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?><D:multistatus xmlns:D=\"DAV:\">\(responsesXML)</D:multistatus>"
                let resp = HTTPURLResponse(url: url, statusCode: 207, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (Data(xml.utf8), resp)

            default:
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                return (Data(), resp)
            }
        }

        let client = WebDAVClient(baseURL: URL(string: "http://nas.local:5005")!, transport: transport)
        let syncService = EventSyncService(eventStore: store, deviceId: "iphone-dad")

        let result = try await syncService.sync(using: client)
        XCTAssertEqual(result.uploadedEventCount, 1)
        XCTAssertEqual(result.uploadedMonths, ["2026-12"])
        XCTAssertEqual(result.mergedNewEventCount, 1)
        XCTAssertTrue(try store.unsyncedEvents(deviceId: "iphone-dad").isEmpty)

        // Merged stats for 2026-12-23: 360s (6m) audio + 8m companion = 14m (qualified)
        let stats = try XCTUnwrap(store.dailyStats(logicalDate: "2026-12-23"))
        XCTAssertEqual(stats.audioSec, 360)
        XCTAssertEqual(stats.manualMin, 8)
        XCTAssertTrue(stats.qualified)
    }

    // MARK: - TC-PLAY-04: EffectivePlaybackTracker & XiaoMusic Event Generation

    func testEffectivePlaybackTrackerSeekSkipAndSingleFireAutoComplete() {
        // 1. Seek skip from 10s to 290s on a 300s track -> only 20s effective, NOT completed
        var tracker = EffectivePlaybackTracker(durationSec: 300)
        tracker.beginPlayback(at: 0)
        tracker.advance(to: 5)
        tracker.advance(to: 10)
        tracker.seek(to: 290, isPlaying: true)
        tracker.advance(to: 295)
        tracker.advance(to: 300)
        tracker.pause(at: 300)

        let skippedEval = tracker.evaluate()
        XCTAssertEqual(skippedEval.effectiveSec, 20, accuracy: 0.01)
        XCTAssertFalse(skippedEval.isCompleted)
        XCTAssertNil(tracker.consumeAutoCompleteTrigger())

        // 2. Normal continuous playback reaching 80% triggers ONCE
        var normal = EffectivePlaybackTracker(durationSec: 100)
        normal.beginPlayback(at: 0)
        for sec in stride(from: 4.0, through: 80.0, by: 4.0) {
            normal.advance(to: sec)
        }
        let firstFire = normal.consumeAutoCompleteTrigger()
        XCTAssertNotNil(firstFire)
        XCTAssertEqual(firstFire?.effectiveSec ?? 0, 80, accuracy: 0.01)

        // Subsequent advance must NOT fire auto-complete twice
        normal.advance(to: 84)
        XCTAssertNil(normal.consumeAutoCompleteTrigger())
    }

    func testKeychainInMemoryAndXiaoMusicEstimatedEvent() throws {
        let kc = InMemoryKeychainStore()
        try kc.save("secret123", for: .webdavPassword)
        XCTAssertEqual(try kc.read(for: .webdavPassword), "secret123")
        try kc.delete(for: .webdavPassword)
        XCTAssertNil(try kc.read(for: .webdavPassword))

        let track = makeTrack(id: "xm-1", seriesId: "r1-wow-s1-3", durationSec: 210)
        let event = XiaoMusicClient.makeEstimatedTrackListenedEvent(
            track: track,
            sourceType: .daily,
            logicalDate: "2026-12-23",
            localDeviceId: "iphone-dad"
        )
        XCTAssertEqual(event.eventType, .trackListened)
        if case .trackListened(let p) = event.payload {
            XCTAssertEqual(p.deviceMode, .xiaomusic)
            XCTAssertEqual(p.effectiveSec, 210)
            XCTAssertEqual(p.sourceType, .daily)
        } else {
            XCTFail("Expected trackListened payload")
        }
    }
}
