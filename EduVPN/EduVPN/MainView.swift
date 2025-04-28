//
//  ContentView.swift
//  EduVPN
//
//  Created by Roopesh Chander S on 23/01/25.
//

import AuthenticationServices
import EduVPNCommon
import SwiftUI

struct MainView: View {
    let eduVPNCommon = EduVPNCommon.shared

    #if os(macOS)
    @Environment(\.openURL) private var openURL
    #endif

    #if os(iOS)
    let presentationContextProvider = ASWebAuthenticationPresentationContextProvider()
    @State var webAuthSession: ASWebAuthenticationSession?
    #endif

    @ObservedObject var viewModel: MainViewModel

    @State private var isTunnelManagerInitialized = false
    @State private var path = NavigationPath()
    @State private var isSettingsShown = false
    @State private var isResetConfirmationAlertShown = false

    init(viewModel: MainViewModel) {
        self.viewModel = viewModel
        viewModel.eduVPNCommon.delegate = self

        Task {
            await viewModel.initializeTunnelManager()
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List(viewModel.sections) { section in
                Section {
                    ForEach(section.servers) { server in
                        NavigationLink(value: server) {
                            Label(server.displayName, systemImage: "chevron.right")
                                .labelStyle(.titleOnly)
                                .font(.headline)
                                .fontWeight(.light)
                                .padding(.vertical, 5)
                        }
                    }
                } header: {
                    if viewModel.sections.count > 1 {
                        HStack(spacing: 0) {
                            Image(decorative: section.sectionHeaderImageResourceName)
                            Text(section.title)
                                .font(.headline)
                                .fontWeight(.medium)
                            Spacer()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBackgroundColor)
            .navigationDestination(for: EduVPNCommon.Server.self) { server in
                ServerDetailView(
                    server: server,
                    eduVPNCommon: self.eduVPNCommon,
                    tunnelManager: self.viewModel.tunnelManager!,
                    notificationManager: self.viewModel.notificationManager
                )
            }
            .navigationDestination(for: String.self) { linkName in
                if linkName == "add" {
                    AddServerView(
                        eduVPNCommon: self.eduVPNCommon,
                        dismissWith: {
                            path.removeLast()
                            self.viewModel.update()
                        }
                    )
                }
            }
        }
        .onChange(of: path) { value in
            if value.count == 0 {
                // It's a pop-to-root
                self.eduVPNCommon.setClientConnectionState(.main)
            }
        }
        .onChange(of: viewModel.connectedOnInitServer) { value in
            if let value = value {
                // VPN is on at app launch -- push the server detail view
                path.append(value)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .principal) {
                Image(decorative: "TopBarLogo_\(viewModel.clientId)")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 24)
            }
            ToolbarItemGroup(placement: .navigation) {
                if path.count == 0 {
                    Button("Add", systemImage: "plus") {
                        path.append(String("add"))
                    }
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    isSettingsShown = true
                } label: {
                    Image(systemName: "gearshape")
                }
                Button {
                    if let urlString = ClientConfiguration.supprtURLString[viewModel.clientId],
                       let url = URL(string: urlString) {
                        NSLog("Opening app support URL: \(url.absoluteString)")
                        openURL(url)
                    } else {
                        NSLog("App support URL not found")
                    }
                } label: {
                    Image(systemName: "questionmark.circle")
                }
            }
        }
        .disabled(!viewModel.isTunnelManagerInitialized)
        .sheet(isPresented: $isSettingsShown) {
            SettingsView(
                isSettingsShown: $isSettingsShown,
                notificationManager: viewModel.notificationManager,
                onResetClicked: {
                    isResetConfirmationAlertShown = true
                }
            )
            .padding()
        }
        .alert(
            "Are you sure you want to reset the app?",
            isPresented: $isResetConfirmationAlertShown,
            actions: {
                Button("Reset App") {
                    AppDataRemover.removeAllData()
                    viewModel.sections = []
                }
                Button("Cancel") {
                    print("cancel")
                }
            },
            message: {
                Text("All user data and preferences will be removed")
            }
        )
    }
}

extension MainView: EduVPNCommonOAuthDelegate {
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

extension Color {
    static let appBackgroundColor = Color("AppBackgroundColor")
}
