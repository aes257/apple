//
//  EduVPNApp.swift
//  EduVPN
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

@main
struct EduVPNApp: App {
    let tunnelHandler = TunnelHandler()

    var body: some Scene {
        WindowGroup {
            MainView(
                viewModel: MainViewModel(eduVPNCommon: EduVPNCommon.shared)
            )
        }
        #if os(macOS)
        .windowToolbarStyle(.expanded)
        #endif
    }
}
