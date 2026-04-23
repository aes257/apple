//
//  AddServerView.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import EduVPNCommon
import SwiftUI

struct AddServerView: View {
    enum FocusableField {
        case serverURLString
    }

    @Binding var isSettingsShown: Bool
    @Binding var path: NavigationPath

    @State private var serverURL = ""

    let eduVPNCommon: EduVPNCommon
    private let isAnyServerAdded: Bool
    private let shouldAutoFocusURLField: Bool
    let dismissWith: () -> ()

    @FocusState private var focusedField: FocusableField?

    @State private var isServerURLValid: Bool = false
    @State private var isAddingServer: Bool = false

    @State private var isAlertPresented: Bool = false
    @State private var alertError: AlertError? = nil

    private let logger: Logger
    private let networkMonitor: NetworkMonitor
    private let updateManager: UpdateManager

    init(eduVPNCommon: EduVPNCommon,
         logger: Logger,
         networkMonitor: NetworkMonitor,
         updateManager: UpdateManager,
         isAnyServerAdded: Bool,
         isSettingsShown: Binding<Bool>,
         path: Binding<NavigationPath>,
         shouldAutoFocusURLField: Bool,
         dismissWith: @escaping () -> ()) {
        self.eduVPNCommon = eduVPNCommon
        self.logger = logger
        self.networkMonitor = networkMonitor
        self.updateManager = updateManager
        self.isAnyServerAdded = isAnyServerAdded
        self.shouldAutoFocusURLField = shouldAutoFocusURLField
        self._isSettingsShown = isSettingsShown
        self._path = path
        self.dismissWith = dismissWith
    }

    var body: some View {
        VStack {
            NetworkMonitorView(networkMonitor: self.networkMonitor)
            UpdateAvailableView(updateManager: self.updateManager)
            Spacer()
            Image("AddServerTopImage")
            TextField("Server URL", text: $serverURL)
                .focused($focusedField, equals: .serverURLString)
                .textFieldStyle(.roundedBorder)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .onSubmit {
                    if isServerURLValid && !isAddingServer {
                        addServer()
                    }
                }
                .padding()
            Button("Add Server") {
                if isServerURLValid && !isAddingServer {
                    addServer()
                }
            }
            .disabled(!isServerURLValid || isAddingServer)
            Spacer()
        }
        .toolbar {
            MainToolBarContent(
                clientId: self.eduVPNCommon.clientId,
                isSettingsShown: $isSettingsShown,
                path: $path
            )
        }
        .navigationBarBackButtonHidden(!isAnyServerAdded)
        .onAppear {
            if shouldAutoFocusURLField {
                focusedField = .serverURLString
            }
        }
        .onChange(of: serverURL) { value in
            self.isServerURLValid = (serverURL.count(where: { $0 == "."}) >= 2)
        }
        .alert(isPresented: $isAlertPresented, error: alertError)
    }

    func addServer() {
        self.isAddingServer = true
        Task {
            do {
                let isAdded = try await eduVPNCommon.addServer(serverType: .custom, serverId: serverURL)
                if isAdded {
                    dismissWith()
                }
            } catch {
                if let error = error as? EduVPNCommonError {
                    logger.log("Error: \(#function): EduVPNCommonError: \(error.localizedDescription)")
                    alertError = .eduVPNCommonError(error)
                    isAlertPresented = alertError?.shouldShowToUser ?? false
                } else {
                    logger.log("Error: \(#function): Unexpected error: \(error)")
                }
            }
            self.isAddingServer = false
        }
    }
}
