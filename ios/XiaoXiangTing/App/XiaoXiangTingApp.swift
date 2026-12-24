import SwiftUI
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
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    if newPhase == .active {
                        vm.handleSceneDidBecomeActive()
                    }
                }
        }
    }
}
