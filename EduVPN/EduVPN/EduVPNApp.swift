//
//  EduVPNApp.swift
//  EduVPN
//

import SwiftUI

@main
struct EduVPNApp: App {
    let tunnelHandler = TunnelHandler()
    init() {
        tunnelHandler.turnOnThenTurnOff()
    }
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
