//
//  SearchServerView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct SearchServerView: View {
    private enum FocusableField {
        case searchField
    }

    private enum SearchStatus {
        case searchNotStarted
        case searchInProgress(query: String)
        case searchFinished(query: String)
    }

    let eduVPNCommon: EduVPNCommon
    let dismissWith: () -> ()

    @State private var searchQuery = ""
    @State private var searchStatus: SearchStatus = .searchNotStarted
    @State private var instituteAccessServers: [EduVPNCommon.DiscoveryServer] = []
    @State private var organizations: [EduVPNCommon.DiscoveryOrganization] = []

    @FocusState private var focusedField: FocusableField?

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    private var isAnyServerAdded: Bool
    private var isSecureInternetServerAdded: Bool

    init(eduVPNCommon: EduVPNCommon,
         isAnyServerAdded: Bool,
         isSecureInternetServerAdded: Bool,
         dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.dismissWith = dismissWith
        self.isAnyServerAdded = isAnyServerAdded
        self.isSecureInternetServerAdded = isSecureInternetServerAdded
    }

    var body: some View {
        VStack {
            TextField(text: $searchQuery, prompt: Text("Search for your institute..."), label: {})
                .padding([.top, .leading, .trailing])
                .focused($focusedField, equals: .searchField)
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
                                Task {
                                    do {
                                        try await eduVPNCommon.addServer(
                                            serverType: .instituteAccess,
                                            serverId: server.baseURL
                                        )
                                        dismissWith()
                                    } catch {
                                        self.alertError = AlertError(error)
                                        self.isAlertPresented = true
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
                                Task {
                                    do {
                                        try await eduVPNCommon.addServer(
                                            serverType: .secureInternet,
                                            serverId: row.orgId
                                        )
                                        dismissWith()
                                    } catch {
                                        self.alertError = AlertError(error)
                                        self.isAlertPresented = true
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
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBackgroundColor)
        }
        .alert(isPresented: $isAlertPresented, error: alertError)
        .onChange(of: self.alertError) { alertError in
            self.alertError = alertError
            self.isAlertPresented = (alertError != nil)
        }
        .onAppear {
            Task {
                try await Task.sleep(for: .milliseconds(200))
                focusedField = .searchField
                do {
                    try await self.update()
                } catch {
                    self.alertError = AlertError(error)
                    self.isAlertPresented = true
                }
            }
        }
        .onChange(of: searchQuery) { value in
            Task {
                do {
                    try await self.update()
                } catch {
                    self.alertError = AlertError(error)
                    self.isAlertPresented = true
                }
            }
        }
    }

    private func update() async throws {
        let searchQuery = self.searchQuery
        switch self.searchStatus {
            case .searchFinished(let finishedQuery):
                if finishedQuery == searchQuery {
                    return
                }
            case .searchInProgress(let inProgressQuery):
                if inProgressQuery != searchQuery {
                    try await Task.sleep(for: .milliseconds(200))
                    try await self.update()
                }
                return
            case .searchNotStarted:
                break
        }

        self.searchStatus = .searchInProgress(query: searchQuery)
        let discoveryInfo = try await eduVPNCommon.getDiscoveryServersAndOrganizations(
            searchQuery: searchQuery,
            isSecureInternetServerAdded: self.isSecureInternetServerAdded
        )
        self.instituteAccessServers = discoveryInfo.servers.filter { $0.serverType == .instituteAccess }
        self.organizations = discoveryInfo.organizations
        self.searchStatus = .searchFinished(query: searchQuery)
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
