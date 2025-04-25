//
//  EduVPNApp.swift
//  EduVPN
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

@main
struct EduVPNApp: App {
    var body: some Scene {
        WindowGroup {
            MainView(
                viewModel: MainViewModel(eduVPNCommon: EduVPNCommon.shared)
            )
        }
        #if os(macOS)
        .windowToolbarStyle(.unified(showsTitle: false))
        #endif
    }
}
