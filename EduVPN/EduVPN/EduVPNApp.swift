//
//  EduVPNApp.swift
//  EduVPN
//

import SwiftUI
import EduVPNCommon

@main
struct EduVPNApp: App {
    let tunnelHandler = TunnelHandler()
    init() {
        let eduVPNCommon = EduVPNCommon.shared
        eduVPNCommon.sayHello()
    }
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
