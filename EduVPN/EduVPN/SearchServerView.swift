//
//  SearchServerView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct SearchServerView: View {
    private enum SearchStatus {
        case searchNotStarted
        case searchInProgress(query: String)
        case searchFinished(query: String)
        case searchErrored
    }

    @Binding var isSettingsShown: Bool
    @Binding var path: NavigationPath

    let eduVPNCommon: EduVPNCommon
    let dismissWith: () -> ()

    @State private var searchQuery = ""
    @State private var searchStatus: SearchStatus = .searchNotStarted
    @State private var instituteAccessServers: [EduVPNCommon.DiscoveryServer] = []
    @State private var organizations: [EduVPNCommon.DiscoveryOrganization] = []
    @State private var customServer: String?

    @FocusState private var isSearchFieldFocused: Bool
    @State private var isWaitingForUserToTapOnSearchField: Bool
    @State private var isAddingServer: Bool = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    private let isAnyServerAdded: Bool
    private let isSecureInternetServerAdded: Bool

    init(eduVPNCommon: EduVPNCommon,
         isAnyServerAdded: Bool,
         isSecureInternetServerAdded: Bool,
         isSettingsShown: Binding<Bool>,
         path: Binding<NavigationPath>,
         dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.dismissWith = dismissWith
        self.isAnyServerAdded = isAnyServerAdded
        self.isSecureInternetServerAdded = isSecureInternetServerAdded
        self.isWaitingForUserToTapOnSearchField = !isAnyServerAdded
        self._isSettingsShown = isSettingsShown
        self._path = path
    }

    var body: some View {
        VStack {
            VStack {
                Spacer()
                Image(decorative: "SearchScreenTopImage")
                Text("Find your institute")
                    .font(.headline)
                    .fontWeight(.bold)
                Spacer()
            }
            .frame(height: isWaitingForUserToTapOnSearchField ? 200 : 0)
            .opacity(isWaitingForUserToTapOnSearchField ? 1 : 0)
            TextField(text: $searchQuery, prompt: Text("Search for your institute..."), label: {})
                .padding([.top, .leading, .trailing])
                .focused($isSearchFieldFocused)
                .textFieldStyle(.roundedBorder)
                .overlay(alignment: .trailing) {
                    Button {
                        self.searchQuery = ""
                    } label: {
                        Image(systemName: "multiply.circle.fill")
                            .padding(.trailing, 20)
                    }
                    .padding(.top)
                    .buttonStyle(.borderless)
                    .opacity(self.searchQuery.isEmpty ? 0 : 1)
                    .tint(.gray)
                }
                .onChange(of: isSearchFieldFocused) { isSearchFieldFocused in
                    if isSearchFieldFocused && isWaitingForUserToTapOnSearchField {
                        Task {
                            try await Task.sleep(for: .milliseconds(200))
                            isWaitingForUserToTapOnSearchField = false
                            await self.update()
                        }
                    }
                }
            VStack(spacing: 0) {
                if case .searchInProgress = self.searchStatus {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                }
            }
            .frame(height: 15)
            List {
                if !instituteAccessServers.isEmpty {
                    Section {
                        ForEach(instituteAccessServers) { server in
                            Button(action: {
                                if !isAddingServer {
                                    Task {
                                        do {
                                            try await eduVPNCommon.addServer(
                                                serverType: .instituteAccess,
                                                serverId: server.baseURL
                                            )
                                            dismissWith()
                                        } catch {
                                            self.alertError = AlertError(error)
                                            self.isAlertPresented = alertError?.shouldShowToUser ?? false
                                        }
                                    }
                                }
                            }, label: {
                                HStack {
                                    Text(server.displayName?.stringForCurrentLanguage() ?? "Unknown")
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            })
                            .buttonStyle(.plain)
                        }
                    } header: {
                        HStack(alignment: .center, spacing: 20) {
                            Image(decorative: EduVPNCommon.ServerType.instituteAccess.sectionHeaderImageResourceName)
                            Text(EduVPNCommon.ServerType.instituteAccess.description)
                                .font(.headline)
                                .fontWeight(.medium)
                            Spacer()
                        }
                        .padding(.vertical, 5)
                    }
                }
                if !organizations.isEmpty {
                    Section {
                        ForEach(organizations) { row in
                            Button(action: {
                                if !isAddingServer {
                                    Task {
                                        do {
                                            try await eduVPNCommon.addServer(
                                                serverType: .secureInternet,
                                                serverId: row.orgId
                                            )
                                            dismissWith()
                                        } catch {
                                            self.alertError = AlertError(error)
                                            self.isAlertPresented = alertError?.shouldShowToUser ?? false
                                        }
                                    }
                                }
                            }, label: {
                                Text(row.displayName?.stringForCurrentLanguage() ?? "Unknown")
                            })
                            .buttonStyle(.plain)
                        }
                    } header: {
                        HStack(alignment: .center, spacing: 20) {
                            Image(decorative: EduVPNCommon.ServerType.secureInternet.sectionHeaderImageResourceName)
                            Text(EduVPNCommon.ServerType.secureInternet.description)
                                .font(.headline)
                                .fontWeight(.medium)
                            Spacer()
                        }
                        .padding(.vertical, 5)
                    }
                }
                if let customServer = self.customServer {
                    Section {
                        Button(action: {
                            if !isAddingServer {
                                Task {
                                    do {
                                        try await eduVPNCommon.addServer(
                                            serverType: .custom,
                                            serverId: customServer
                                        )
                                        dismissWith()
                                    } catch {
                                        self.alertError = AlertError(error)
                                        self.isAlertPresented = alertError?.shouldShowToUser ?? false
                                    }
                                }
                            }
                        }, label: {
                            Text(customServer)
                        })
                        .buttonStyle(.plain)
                    } header: {
                        HStack(alignment: .center, spacing: 20) {
                            Image(decorative: EduVPNCommon.ServerType.custom.sectionHeaderImageResourceName)
                            Text(EduVPNCommon.ServerType.custom.description)
                                .font(.headline)
                                .fontWeight(.medium)
                            Spacer()
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .toolbar {
            MainToolBarContent(
                clientId: self.eduVPNCommon.clientId,
                isSettingsShown: $isSettingsShown,
                path: $path
            )
        }
        .background(Color.appBackgroundColor)
        .navigationBarBackButtonHidden(!isAnyServerAdded)
        .alert(isPresented: $isAlertPresented, error: alertError)
        .onChange(of: self.alertError) { alertError in
            self.alertError = alertError
            self.isAlertPresented = (alertError != nil)
        }
        .onAppear {
            if !isWaitingForUserToTapOnSearchField {
                Task {
                    try await Task.sleep(for: .milliseconds(200))
                    isSearchFieldFocused = true
                    await self.update()
                }
            }
        }
        .onChange(of: searchQuery) { value in
            Task {
                await self.update()
            }
        }
    }

    private func update() async {
        let searchQuery = self.searchQuery
        switch self.searchStatus {
            case .searchFinished(let finishedQuery):
                if finishedQuery == searchQuery {
                    return
                }
            case .searchInProgress(let inProgressQuery):
                if inProgressQuery != searchQuery {
                    try? await Task.sleep(for: .milliseconds(200))
                    await self.update()
                }
                return
            case .searchNotStarted, .searchErrored:
                break
        }

        self.searchStatus = .searchInProgress(query: searchQuery)
        do {
            let discoveryInfo = try await eduVPNCommon.getDiscoveryServersAndOrganizations(
                searchQuery: searchQuery,
                isSecureInternetServerAdded: self.isSecureInternetServerAdded
            )
            self.instituteAccessServers = discoveryInfo.servers.filter { $0.serverType == .instituteAccess }
            self.organizations = discoveryInfo.organizations
            if searchQuery.count(where: { $0 == "."}) >= 2 {
                self.customServer = searchQuery
            }
            self.searchStatus = .searchFinished(query: searchQuery)
        } catch {
            self.searchStatus = .searchErrored
            self.alertError = AlertError(error)
            self.isAlertPresented = alertError?.shouldShowToUser ?? false
        }
    }
}

extension EduVPNCommon.ServerType {
    var sectionHeaderImageResourceName: String {
        switch self {
            case .instituteAccess:
                return "SectionHeaderSecureInternet"
            case .secureInternet:
                return "SectionHeaderSecureInternet"
            case .custom:
                return "SectionHeaderCustomServer"
        }
    }
}
