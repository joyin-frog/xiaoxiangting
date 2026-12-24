import Foundation
import XCTest
@testable import XiaoXiangTingCore

enum TestFixtures {
    /// Walks upward from this test source file to find the repository root containing `shared/`.
    static func repoRootURL(filePath: StaticString = #filePath) -> URL {
        var url = URL(fileURLWithPath: "\(filePath)").deletingLastPathComponent()
        let fm = FileManager.default
        for _ in 0..<8 {
            let sharedCandidate = url.appendingPathComponent("shared/roadmap_seed.json")
            if fm.fileExists(atPath: sharedCandidate.path) {
                return url
            }
            url.deleteLastPathComponent()
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }

    static func fixtureURL(_ filename: String) -> URL {
        repoRootURL().appendingPathComponent("shared/fixtures/\(filename)")
    }

    static func roadmapSeedURL() -> URL {
        repoRootURL().appendingPathComponent("shared/roadmap_seed.json")
    }

    static func loadRoadmapSeed() throws -> RoadmapSeed {
        try RoadmapSeed.load(from: roadmapSeedURL())
    }

    static func loadFixtureData(_ filename: String) throws -> Data {
        try Data(contentsOf: fixtureURL(filename))
    }
}
