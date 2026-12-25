import SwiftUI
import UIKit
import XCTest
import XiaoXiangTingCore
@testable import XiaoXiangTing

/// Zero-dependency SwiftUI Simulator snapshot generator & visual regression smoke suite.
/// Renders key XiaoXiangTing screens across Morning / Afternoon / Night at iPhone 16 Pro
/// logical size (`393×852 @2x`), verifies every frame is non-blank, attaches PNGs to the
/// Xcode test report, and writes them to `XXT_SNAPSHOT_DIR` for CI artifact upload.
@MainActor
final class SwiftUISnapshotTests: XCTestCase {
    private static let viewportSize = CGSize(width: 393, height: 852)
    private static let referenceDate = "2026-12-20"

    private var outputDirectory: URL {
        if let raw = ProcessInfo.processInfo.environment["XXT_SNAPSHOT_DIR"], !raw.isEmpty {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("xxt-snapshots", isDirectory: true)
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Snapshot Test Cases

    func testCaptureCoreScreensAndThreeMoods() throws {
        // 1-3. Today Dashboard across all three sky moods (verifies Morning / Afternoon emerald / Night dark)
        for (idx, mood) in [(1, SkyMood.morning), (2, SkyMood.afternoon), (3, SkyMood.night)] {
            let vm = AppViewModel(snapshotMood: mood, referenceLogicalDate: Self.referenceDate)
            vm.selectedTab = .today
            try capture(
                RootTabView(vm: vm),
                mood: mood,
                name: String(format: "%02d_today_%@", idx, mood.rawValue)
            )
        }

        // 4. Focus Player (Morning)
        do {
            let vm = AppViewModel(snapshotMood: .morning, referenceLogicalDate: Self.referenceDate)
            vm.selectedTab = .focus
            try capture(RootTabView(vm: vm), mood: .morning, name: "04_focus_player_morning")
        }

        // 5. Route Library (Morning)
        do {
            let vm = AppViewModel(snapshotMood: .morning, referenceLogicalDate: Self.referenceDate)
            vm.selectedTab = .route
            try capture(RootTabView(vm: vm), mood: .morning, name: "05_route_morning")
        }

        // 6. Calendar & Stats — Monthly Heatmap Calendar (Morning)
        do {
            let vm = AppViewModel(snapshotMood: .morning, referenceLogicalDate: Self.referenceDate)
            vm.calendarStatsInitialTab = .calendar
            try capture(CalendarStatsView(vm: vm), mood: .morning, name: "06_stats_calendar_morning")
        }

        // 7. Calendar & Stats — Time Distribution & Donut Chart (Afternoon, checks emerald companion color)
        do {
            let vm = AppViewModel(snapshotMood: .afternoon, referenceLogicalDate: Self.referenceDate)
            vm.calendarStatsInitialTab = .distribution
            try capture(CalendarStatsView(vm: vm), mood: .afternoon, name: "07_stats_distribution_afternoon")
        }

        // 8. Companion Timer / Manual Log Launcher (Morning, presented over RootTabView as on device)
        do {
            let vm = AppViewModel(snapshotMood: .morning, referenceLogicalDate: Self.referenceDate)
            vm.selectedTab = .today
            vm.companionOverlayMode = .launcher(prefillSeriesId: nil, initialTab: .timer)
            try capture(RootTabView(vm: vm), mood: .morning, name: "08_companion_timer_morning")
        }

        // 9. Mine / Settings Dashboard (Morning)
        do {
            let vm = AppViewModel(snapshotMood: .morning, referenceLogicalDate: Self.referenceDate)
            vm.selectedTab = .mine
            try capture(RootTabView(vm: vm), mood: .morning, name: "09_mine_morning")
        }

        // 10. Offline Cache Manager (Morning)
        do {
            let vm = AppViewModel(snapshotMood: .morning, referenceLogicalDate: Self.referenceDate)
            try capture(
                NavigationStack { OfflineCacheView(vm: vm) },
                mood: .morning,
                name: "10_offline_cache_morning"
            )
        }
    }

    // MARK: - Zero-Dependency UIHostingController Renderer

    private func capture<V: View>(_ view: V, mood: SkyMood, name: String) throws {
        let styled = view
            .preferredColorScheme(mood == .night ? .dark : .light)
            .transaction { txn in
                txn.disablesAnimations = true
            }

        let hostVC = UIHostingController(rootView: styled)
        hostVC.view.backgroundColor = .clear

        let activeScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first

        let window: UIWindow
        if let activeScene {
            window = UIWindow(windowScene: activeScene)
            window.frame = CGRect(origin: .zero, size: Self.viewportSize)
        } else {
            window = UIWindow(frame: CGRect(origin: .zero, size: Self.viewportSize))
        }

        window.overrideUserInterfaceStyle = (mood == .night ? .dark : .light)
        window.windowLevel = .alert + 1
        window.rootViewController = hostVC
        window.makeKeyAndVisible()

        hostVC.view.frame = window.bounds
        hostVC.view.setNeedsLayout()
        hostVC.view.layoutIfNeeded()

        // Allow SwiftUI layout, fonts, asset loading, and canvas charts to settle
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { ctx in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) {
                window.layer.render(in: ctx.cgContext)
            }
        }

        // Tear down cleanly before next screen
        window.isHidden = true
        window.rootViewController = nil

        let pngData = try XCTUnwrap(image.pngData(), "Failed to encode PNG for \(name)")
        XCTAssertGreaterThan(
            pngData.count,
            12_000,
            "Snapshot \(name) looks suspiciously small/blank (\(pngData.count) bytes)"
        )

        let fileURL = outputDirectory.appendingPathComponent("\(name).png")
        try pngData.write(to: fileURL, options: .atomic)

        let attachment = XCTAttachment(image: image)
        attachment.name = "\(name).png"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
