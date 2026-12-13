import SwiftUI
import UIKit

@MainActor
final class LedgerSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            QuickActionRouter.shared.handleShortcutType(item.type)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        let handled = QuickActionRouter.shared.handleShortcutType(shortcutItem.type)
        completionHandler(handled)
    }
}

@MainActor
final class LedgerAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            QuickActionRouter.shared.handleShortcutType(item.type)
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = LedgerSceneDelegate.self
        return config
    }
}

@main
struct LedgerApp: App {
    @UIApplicationDelegateAdaptor(LedgerAppDelegate.self) private var appDelegate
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
                    if !QuickActionRouter.shared.handleURL(url) {
                        appState.handleIncomingFileURL(url)
                    }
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
