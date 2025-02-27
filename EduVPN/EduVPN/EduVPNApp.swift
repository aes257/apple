//
//  EduVPNApp.swift
//  EduVPN
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

@main
struct EduVPNApp: App {
    #if os(macOS)
    @Environment(\.openURL) private var openURL
    #endif

    let tunnelHandler = TunnelHandler()
    let eduVPNCommon = EduVPNCommon.shared
    #if os(iOS)
    let presentationContextProvider = ASWebAuthenticationPresentationContextProvider()
    @State var webAuthSession: ASWebAuthenticationSession?
    #endif

    init() {
        eduVPNCommon.delegate = self
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
            Button("List") {
                Task {
                    let servers = try? await eduVPNCommon.listServers()
                    NSLog("servers = \(servers)")
                    NSLog("List servers completed")
                }
            }
        }
    }
}

extension EduVPNApp: EduVPNCommonOAuthDelegate {
    #if os(macOS)
    func openOAuthURL(_ url: URL) {
        NSLog("Opening URL \(url) in browser")
        openURL(url)
    }
    #endif

    #if os(iOS)
    func openOAuthURL(_ url: URL) async -> URL? {
        NSLog("Opening URL \(url) in a web auth session")
        return try? await withCheckedThrowingContinuation { continuation in
            DispatchQueue.main.async {
                let webAuthSession = ASWebAuthenticationSession(url: url, callbackURLScheme: "org.eduvpn.app.ios") { url, error in
                    NSLog("ASWebAuthenticationSession completed. URL: \(String(describing: url)), Error: \(String(describing: error))")
                    if let error = error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: url)
                    }
                }
                webAuthSession.presentationContextProvider = self.presentationContextProvider

                self.webAuthSession = webAuthSession
                webAuthSession.start()
            }
        }
    }
    #endif
}

#if os(iOS)
class ASWebAuthenticationPresentationContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        if let scene = UIApplication.shared.connectedScenes.first,
           let windowSceneDelegate = scene.delegate as? UIWindowSceneDelegate,
           let window = windowSceneDelegate.window,
           let window = window {
            NSLog("Returning presentation anchor as scene's window: \(window)")
            return window
        }
        NSLog("Returning presentation anchor as UIWindow()")
        return UIWindow()
    }
}
#endif
