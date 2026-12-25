import SwiftUI
import UIKit
import XiaoXiangTingCore

@main
public struct XiaoXiangTingApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var vm = AppViewModel()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            RootTabView(vm: vm)
                .preferredColorScheme(vm.currentMood == .night ? .dark : .light)
                .onOpenURL { url in
                    Task { @MainActor in
                        await vm.handleIncomingURL(url)
                    }
                }
                .onChange(of: scenePhase, initial: false) { _, newPhase in
                    switch newPhase {
                    case .active:
                        vm.handleSceneDidBecomeActive()
                    case .inactive:
                        vm.handleSceneWillResignActive()
                    case .background:
                        vm.handleSceneDidEnterBackground()
                    @unknown default:
                        break
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    vm.handleApplicationWillTerminate()
                }
        }
    }
}
