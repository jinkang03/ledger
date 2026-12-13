import SwiftUI

@main
struct LedgerApp: App {
    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .task {
                    await appState.loadInitialData()
                    if appState.isLockEnabled && !appState.isUnlocked {
                        let ok = await BiometricLockService.authenticate()
                        if ok {
                            appState.isUnlocked = true
                        }
                    }
                }
                .onOpenURL { url in
                    appState.handleIncomingFileURL(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        appState.isSceneInactive = false
                        Task {
                            if appState.isLoaded {
                                await appState.reloadIfExternallyModified()
                            }
                            if appState.isLockEnabled && !appState.isUnlocked {
                                let ok = await BiometricLockService.authenticate()
                                if ok {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        appState.isUnlocked = true
                                    }
                                }
                            }
                        }
                    case .inactive:
                        appState.isSceneInactive = true
                    case .background:
                        appState.isSceneInactive = true
                        if appState.isLockEnabled {
                            appState.isUnlocked = false
                        }
                        Task {
                            await appState.flushPendingSave()
                        }
                    @unknown default:
                        break
                    }
                }
        }
    }
}
