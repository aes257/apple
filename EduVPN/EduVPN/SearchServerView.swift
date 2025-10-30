//
//  SearchServerView.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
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
    let dismissWith: (EduVPNCommon.ServerType, String) -> Void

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
    private let logger: Logger
    private let networkMonitor: NetworkMonitor

    init(eduVPNCommon: EduVPNCommon,
         logger: Logger,
         networkMonitor: NetworkMonitor,
         isAnyServerAdded: Bool,
         isSecureInternetServerAdded: Bool,
         isSettingsShown: Binding<Bool>,
         path: Binding<NavigationPath>,
         dismissWith: @escaping (EduVPNCommon.ServerType, String) -> Void) {
        self.eduVPNCommon = eduVPNCommon
        self.logger = logger
        self.networkMonitor = networkMonitor
        self.dismissWith = dismissWith
        self.isAnyServerAdded = isAnyServerAdded
        self.isSecureInternetServerAdded = isSecureInternetServerAdded
        self.isWaitingForUserToTapOnSearchField = !isAnyServerAdded
        self._isSettingsShown = isSettingsShown
        self._path = path
    }

    var body: some View {
        VStack {
            NetworkMonitorView(networkMonitor: self.networkMonitor)
            VStack {
                Spacer()
                    .frame(height: 40)
                Image(decorative: "SearchScreenTopImage")
                    .frame(height: 80)
            }
            .transition(.opacity)
            .frame(height: isWaitingForUserToTapOnSearchField ? 120 : 0)
            .opacity(isWaitingForUserToTapOnSearchField ? 1 : 0)
            Spacer()
                .frame(height: isWaitingForUserToTapOnSearchField ? 40 : 10)
            Text("Find your institute")
                .font(.custom("OpenSans-Bold", size: 20, relativeTo: .headline))
                .foregroundColor(Color("BoldUITextColor", bundle: .main))
            Spacer()
                .frame(height: isWaitingForUserToTapOnSearchField ? 40 : 10)
            TextField(text: $searchQuery, prompt: Text("Search for your institute..."), label: {})
                .padding([.leading, .trailing])
                .focused($isSearchFieldFocused)
                .textFieldStyle(.roundedBorder)
                .font(.custom("OpenSans-Regular", size: 14, relativeTo: .body))
                .controlSize(.large)
                #if os(iOS)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                #endif
                .overlay(alignment: .trailing) {
                    Button {
                        self.searchQuery = ""
                    } label: {
                        Image(systemName: "multiply.circle.fill")
                            .padding(.trailing, 20)
                    }
                    .buttonStyle(.borderless)
                    .opacity(self.searchQuery.isEmpty ? 0 : 1)
                }
                .onChange(of: isSearchFieldFocused) { isSearchFieldFocused in
                    if isSearchFieldFocused && isWaitingForUserToTapOnSearchField {
                        Task {
                            try await Task.sleep(for: .milliseconds(200))
                            withAnimation {
                                isWaitingForUserToTapOnSearchField = false
                            }
                            await self.update()
                        }
                    }
                }
            VStack(spacing: 0) {
                switch self.searchStatus {
                    case .searchInProgress:
                        ProgressView()
                            .progressViewStyle(.circular)
                            .controlSize(.small)
                    case .searchErrored:
                        HStack {
                            Text("Something went wrong.")
                            Button("Retry") {
                                Task {
                                    await self.update()
                                }
                            }
                        }
                        .font(.custom("OpenSans-Regular", size: 14, relativeTo: .body))
                    default:
                        EmptyView()
                }
            }
            .frame(height: 15)
            List {
                if !instituteAccessServers.isEmpty {
                    Section {
                        ForEach(instituteAccessServers) { server in
                            SearchResultListRow(
                                eduVPNCommon: self.eduVPNCommon,
                                dismissWith: self.dismissWith,
                                serverType: .instituteAccess,
                                serverId: server.baseURL,
                                serverName: server.displayName,
                                isAddingServer: $isAddingServer,
                                alertError: $alertError,
                                isAlertPresented: $isAlertPresented
                                )
                        }
                    } header: {
                        SearchResultListSectionHeader(serverType: .instituteAccess)
                    }
                }
                if !organizations.isEmpty {
                    Section {
                        ForEach(organizations) { row in
                            SearchResultListRow(
                                eduVPNCommon: self.eduVPNCommon,
                                dismissWith: self.dismissWith,
                                serverType: .secureInternet,
                                serverId: row.orgId,
                                serverName: row.displayName,
                                isAddingServer: $isAddingServer,
                                alertError: $alertError,
                                isAlertPresented: $isAlertPresented
                                )
                        }
                    } header: {
                        SearchResultListSectionHeader(serverType: .secureInternet)
                    }
                }
                if let customServer = self.customServer {
                    Section {
                        SearchResultListRow(
                            eduVPNCommon: self.eduVPNCommon,
                            dismissWith: self.dismissWith,
                            serverType: .custom,
                            serverId: customServer,
                            serverName: .init(customServer),
                            isAddingServer: $isAddingServer,
                            alertError: $alertError,
                            isAlertPresented: $isAlertPresented
                            )
                    } header: {
                        SearchResultListSectionHeader(serverType: .custom)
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
            if let alertError = alertError, alertError.shouldShowToUser {
                self.alertError = alertError
                self.isAlertPresented = true
            } else {
                self.alertError = nil
                self.isAlertPresented = false
            }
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

        if searchQuery.count(where: { $0 == "."}) >= 2 {
            self.instituteAccessServers = []
            self.organizations = []
            self.customServer = searchQuery
            self.searchStatus = .searchFinished(query: searchQuery)
            return
        }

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

        let isInitialSearch: Bool = {
            if case .searchNotStarted = self.searchStatus {
                return true
            } else {
                return false
            }
        }()

        self.searchStatus = .searchInProgress(query: searchQuery)

        if isInitialSearch {
            // Search with only cached data, so that we get some results quickly.
            // We'll do a network-enabled search immediately after this and update our results.
            do {
                let discoveryInfo = try await eduVPNCommon.getDiscoveryServersAndOrganizations(
                    searchQuery: searchQuery,
                    isSecureInternetServerAdded: self.isSecureInternetServerAdded,
                    shouldUseCachedDataOnly: true
                )
                self.instituteAccessServers = discoveryInfo.servers.filter { $0.serverType == .instituteAccess }
                self.organizations = discoveryInfo.organizations
            } catch {
                let alertError = AlertError(error)
                logger.log("Error: SearchServerViewModel: Networkless search error: \(alertError.errorDescription ?? ""): \(alertError.failureReason ?? "")")
            }
        }

        do {
            let discoveryInfo = try await eduVPNCommon.getDiscoveryServersAndOrganizations(
                searchQuery: searchQuery,
                isSecureInternetServerAdded: self.isSecureInternetServerAdded,
                shouldUseCachedDataOnly: false
            )
            self.instituteAccessServers = discoveryInfo.servers.filter { $0.serverType == .instituteAccess }
            self.organizations = discoveryInfo.organizations
            self.searchStatus = .searchFinished(query: searchQuery)
        } catch {
            self.searchStatus = .searchErrored

            let alertError = AlertError(error)
            logger.log("Error: SearchServerViewModel: \(alertError.errorDescription ?? ""): \(alertError.failureReason ?? "")")
            self.alertError = alertError
            self.isAlertPresented = alertError.shouldShowToUser
        }
    }
}

extension EduVPNCommon.ServerType {
    var sectionHeaderImageResourceName: String {
        switch self {
            case .instituteAccess:
                return "SectionHeaderInstituteAccess"
            case .secureInternet:
                return "SectionHeaderSecureInternet"
            case .custom:
                return "SectionHeaderCustomServer"
        }
    }
}

struct SearchResultListRow: View {
    let eduVPNCommon: EduVPNCommon
    let dismissWith: (EduVPNCommon.ServerType, String) -> Void
    let serverType: EduVPNCommon.ServerType
    let serverId: String
    let serverName: EduVPNCommon.LanguageMappedString?

    var isAddingServer: Binding<Bool>
    var alertError: Binding<AlertError?>
    var isAlertPresented: Binding<Bool>

    var body: some View {
        Button(action: {
            if isAddingServer.wrappedValue {
                return
            }
            Task {
                isAddingServer.wrappedValue = true
                try? eduVPNCommon.cancelDiscoverySearch()
                do {
                    let isAdded = try await eduVPNCommon.addServer(
                        serverType: self.serverType,
                        serverId: self.serverId
                    )
                    isAddingServer.wrappedValue = false
                    if isAdded {
                        dismissWith(self.serverType, self.serverId)
                    }
                } catch {
                    isAddingServer.wrappedValue = false
                    let alertError = AlertError(error)
                    self.alertError.wrappedValue = alertError
                    self.isAlertPresented.wrappedValue = alertError.shouldShowToUser
                }
            }
        }, label: {
            Text(serverName?.stringForCurrentLanguage() ?? "Unknown")
                .font(.custom("OpenSans-Regular", size: 16, relativeTo: .body))
                .foregroundColor(Color("RegularUITextColor", bundle: .main))
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        })
        .buttonStyle(.borderless)
    }
}

struct SearchResultListSectionHeader: View {
    var serverType: EduVPNCommon.ServerType

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            Image(decorative: serverType.sectionHeaderImageResourceName)
            Text(serverType.description)
                .font(.custom("OpenSans-Regular", size: 20, relativeTo: .headline))
                .foregroundColor(Color("BoldUITextColor", bundle: .main))
                .textCase(.none)
            Spacer()
        }
        .padding(.vertical, 5)
    }
}
