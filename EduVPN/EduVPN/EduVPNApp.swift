//
//  EduVPNApp.swift
//  EduVPN
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

@main
struct EduVPNApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Window(Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "EduVPN", id: "mainWindow") {
            MainView(eduVPNCommon: EduVPNCommon.shared)
        }
        #if os(macOS)
        .defaultSize(width: 360, height: 480)
        .windowToolbarStyle(.unified(showsTitle: false))
        #endif
    }
}

#if os(macOS)
class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            try EduVPNCommon.shared.deregister()
        } catch {
            NSLog("Error while deregistering: \(error.localizedDescription)")
        }
        return .terminateNow
    }
}
#endif

#if os(macOS)
class MenuBridge: ObservableObject {
    @Published var servers: [EduVPNCommon.Server] = []
    @Published var activeServerId: String?
    @Published var activeServerState: ServerDetailViewModel.State = .notStarted

    @Published var menuSelectedServerId: String?

    static var shared = MenuBridge()
}
#endif
