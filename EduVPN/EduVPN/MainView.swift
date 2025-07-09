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

    @Environment(\.openURL) private var openURL

    #if os(macOS)
    @ObservedObject var menuBridge = MenuBridge.shared
    #endif

    @StateObject var viewModel: MainViewModel

    @State private var isTunnelManagerInitialized = false
    @State private var path = NavigationPath()
    @State private var isSettingsShown = false
    @State private var isResetConfirmationAlertShown = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    init(eduVPNCommon: EduVPNCommon) {
        let viewModel = MainViewModel(eduVPNCommon: eduVPNCommon)
        eduVPNCommon.delegate = viewModel
        self._viewModel = StateObject(wrappedValue: viewModel)

        Task {
            await viewModel.initializeTunnelManager()
        }
    }

    var body: some View {
        ZStack {
            VStack {
                Text("This app needs authorization and will open your web browser. It will proceed when you have completed authorization in the browser.")
                    .multilineTextAlignment(.center)
                    .padding(20)
                Button("Cancel") {
                    viewModel.eduVPNCommon.cancelAuthenticatingOperation()
                }
            }
            .opacity(eduVPNCommon.isAuthInProgress ? 1 : 0)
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
                                    .contextMenu {
                                        Button {
                                            viewModel.removeServer(server: server)
                                            Task {
                                                await viewModel.update()
                                            }
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                        .onDelete { indexSet in
                            indexSet.reversed().forEach {
                                let server = section.servers[$0]
                                viewModel.removeServer(server: server)
                                Task {
                                    await viewModel.update()
                                }
                            }
                        }
                    } header: {
                        if ((viewModel.sections.count > 1) ||
                            (viewModel.sections.contains { $0.serverType == .secureInternet })) {
                            HStack(alignment: .center, spacing: 20) {
                                Image(decorative: section.serverType.sectionHeaderImageResourceName)
                                Text(section.title)
                                    .font(.headline)
                                    .fontWeight(.medium)
                                Spacer()
                                if !viewModel.availableSecureInternetCountryCodes.isEmpty {
                                    Picker("", selection: $viewModel.selectedSecureInternetCountryCode) {
                                        ForEach(viewModel.availableSecureInternetCountryCodes, id: \.self) { cc in
                                            Text(Locale.current.localizedString(forRegionCode: cc) ?? "Unknown").tag(cc)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color.appBackgroundColor)
                .listStyle(.plain)
                #if os(iOS)
                .navigationBarTitle("", displayMode: .inline)
                #endif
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
                        if ClientConfiguration.isDiscoveryEnabled() {
                            SearchServerView(
                                eduVPNCommon: self.eduVPNCommon,
                                isAnyServerAdded: self.viewModel.hasServers,
                                isSecureInternetServerAdded: self.viewModel.hasSecureInternetServer,
                                dismissWith: {
                                    path.removeLast()
                                    Task {
                                        await self.viewModel.update()
                                    }
                                }
                            )
                        } else {
                            AddServerView(
                                eduVPNCommon: self.eduVPNCommon,
                                isAnyServerAdded: viewModel.hasServers,
                                dismissWith: {
                                    path.removeLast()
                                    Task {
                                        await self.viewModel.update()
                                    }
                                }
                            )
                        }
                    } else if linkName.hasPrefix("server:") {
                        let servers: [EduVPNCommon.Server] = viewModel.sections
                            .map { $0.servers }
                            .flatMap { $0 }
                        if let server = servers.first(where: { linkName == "server:\($0.serverId)" }) {
                            ServerDetailView(
                                server: server,
                                eduVPNCommon: self.eduVPNCommon,
                                tunnelManager: self.viewModel.tunnelManager!,
                                notificationManager: self.viewModel.notificationManager
                            )
                        }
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
                            if let urlString = ClientConfiguration.supportURLString[viewModel.clientId],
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

            }
            .onChange(of: path) { value in
                if value.count == 0 {
                    // It's a pop-to-root
                    self.eduVPNCommon.setClientConnectionState(.main)
                    #if os(macOS)
                    if menuBridge.activeServerId == nil {
                        if let menuSelectedServerId = menuBridge.menuSelectedServerId {
                            path.append("server:\(menuSelectedServerId)")
                        }
                    }
                    #endif
                }
            }
            .onChange(of: viewModel.connectedOnInitServer) { value in
                if let value = value {
                    // VPN is on at app launch -- push the server detail view
                    path.append(value)
                }
            }
            .onChange(of: viewModel.shouldAutoPushAddServer) { value in
                if value {
                    path.append("add")
                    viewModel.shouldAutoPushAddServer = false
                }
            }
            .onChange(of: viewModel.selectedSecureInternetCountryCode) { value in
                if let value = value {
                    viewModel.updateSecureInternetLocation()
                }
            }
            #if os(macOS)
            .onChange(of: menuBridge.menuSelectedServerId) { menuSelectedServerId in
                MainActor.assertIsolated("onChange menuSelectedServerId")
                if menuBridge.activeServerId == nil {
                    if let menuSelectedServerId = menuSelectedServerId {
                        path.append("server:\(menuSelectedServerId)")
                    }
                }
            }
            #endif
            .opacity(eduVPNCommon.isAuthInProgress ? 0 : 1)
            .disabled(eduVPNCommon.isAuthInProgress)
            .sheet(isPresented: $isSettingsShown) {
                SettingsView(
                    isSettingsShown: $isSettingsShown,
                    tunnelManager: viewModel.tunnelManager,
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
        .disabled(!viewModel.isTunnelManagerInitialized)
        .onChange(of: viewModel.urlToOpen) { url in
            if let url = url {
                #if os(macOS)
                openURL(url)
                #endif
            }
        }
        .alert(isPresented: $isAlertPresented, error: alertError)
        .onChange(of: viewModel.alertError) { alertError in
            self.alertError = alertError
            isAlertPresented = alertError?.shouldShowToUser ?? false
        }
    }
}

extension Color {
    static let appBackgroundColor = Color("AppBackgroundColor")
}
