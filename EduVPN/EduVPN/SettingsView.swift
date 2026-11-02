//
//  SettingsView.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import EduVPNCommon
import SwiftUI

struct SettingsView: View {
    private let isSettingsShown: Binding<Bool>
    private let tunnelManager: TunnelManager?
    @ObservedObject private var notificationManager: NotificationManager
    private let onResetClicked: () -> Void
    private let onViewPrivacyStatementClicked: () -> Void

    #if os(macOS)
    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey.rawValue) private var isStatusItemInColor: Bool = false
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true
    @AppStorage(UserDefaultsKeys.launchAtLoginKey.rawValue) private var launchAtLogin: Bool = false
    #endif

    @AppStorage(UserDefaultsKeys.shouldAutomaticallyCheckForUpdatesKey.rawValue) private var shouldAutomaticallyCheckForUpdates: Bool = true
    @AppStorage(UserDefaultsKeys.isCheckingForUpdatesAllowedKey.rawValue) private var isCheckingForUpdatesAllowed: Bool = true

    @State private var isResetAppPopoverShown: Bool = false
    @State private var isLogUnavailableAlertShown: Bool = false

    private let appName: String
    private let appVersionString: String
    private let logger: Logger

    init(isSettingsShown: Binding<Bool>,
         tunnelManager: TunnelManager?,
         notificationManager: NotificationManager,
         logger: Logger,
         onResetClicked: @escaping () -> Void,
         onViewPrivacyStatementClicked: @escaping () -> Void
    ) {
        self.isSettingsShown = isSettingsShown
        self.tunnelManager = tunnelManager
        self._notificationManager = ObservedObject(wrappedValue: notificationManager)
        self.logger = logger
        self.onResetClicked = onResetClicked
        self.onViewPrivacyStatementClicked = onViewPrivacyStatementClicked

        self.appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"

        let shortVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        let bundleVersion = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
        self.appVersionString = "\(shortVersion) (\(bundleVersion))"
    }

    #if os(macOS)
    var body: some View {
        NavigationStack {
            VStack {
                Text("Settings")
                    .font(.headline)
                Divider()
                    .padding(.top)
                    .padding(.bottom, 5)
                VStack(alignment: .leading, spacing: 5) {
                    Toggle("Notify when the session is about to expire", isOn: $notificationManager.shouldNotifyToggleValue)
                        .font(.body)
                        .padding([.horizontal], 10)
                        .disabled(!notificationManager.isShouldNotifyToggleEnabled || notificationManager.isOSPromptingToEnableNotifications)
                    VStack {
                        if notificationManager.shouldShowNotificationsDisabledMessage {
                            Text("""
                                Notifications can be enabled here only if notifications are enabled in: 'System Settings > Notifications > \(appName)'
                                """)
                        } else if notificationManager.isOSPromptingToEnableNotifications {
                                Text("""
                                    At the top-right of your screen, in the notification about **\(appName) Notifications**, please choose: "Options" > "Allow".
                                    """)
                                .foregroundColor(.red)
                        } else {
                            #if os(macOS)
                            Text("""
                                To keep the notifications visible until dismissed, choose 'Persistent' under 'System Settings > Notifications > \(appName) > Alert style'.
                                """)
                            #elseif os(iOS)
                            Text("""
                                To keep the notifications visible until dismissed, choose 'Persistent' under 'iOS Settings > Notifications > \(appName) > Banner style'.
                                """)
                            #endif
                        }
                    }
                    .font(.body)
                    .padding([.leading], 30)
                    .padding([.trailing], 10)

                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Text("Application Log")
                            .font(.body)
                        Spacer()
                        Button("View Log") {
                            showAppLog()
                        }
                    }
                    HStack {
                        Text("Common Library Log")
                            .font(.body)
                        Spacer()
                        Button("View Log") {
                            showEduVPNCommonLog()
                        }
                    }
                    HStack {
                        Text("Connection Log")
                            .font(.body)
                        Spacer()
                        Button("View Log") {
                            showTunnelLog()
                        }
                    }
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Toggle("Show in status bar", isOn: $showInStatusBar)
                            .font(.body)
                        Picker("", selection: $isStatusItemInColor) {
                            Text("in grayscale").tag(false)
                            Text("in color").tag(true)
                        }
                    }
                    Toggle("Show in dock", isOn: $showInDock)
                        .font(.body)
                    Toggle("Launch at login", isOn: $launchAtLogin)
                        .font(.body)
                    if isCheckingForUpdatesAllowed {
                        Toggle("Automatically check for updates", isOn: $shouldAutomaticallyCheckForUpdates)
                            .font(.body)
                    }
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Text("Reset Application")
                            .font(.body)
                        Button {
                            isResetAppPopoverShown.toggle()
                        } label: {
                            Image(systemName: "info.circle.fill")
                        }
                        .buttonStyle(.borderless)
                        .popover(isPresented: $isResetAppPopoverShown) {
                            Text("Resetting the app removes all user data and resets preferences.")
                                .frame(width: 480)
                                    .padding()
                        }
                        Spacer()
                        Button("Reset") {
                            isSettingsShown.wrappedValue = false
                            self.onResetClicked()
                        }
                    }
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Text("Privacy Statement")
                        Spacer()
                        Button("View") {
                            isSettingsShown.wrappedValue = false
                            self.onViewPrivacyStatementClicked()
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        isSettingsShown.wrappedValue = false
                    }
                }
            }
        }
        .alert("Log is unavailable", isPresented: $isLogUnavailableAlertShown, actions: { })
    }
    #endif

    #if os(iOS)
    var body: some View {
        NavigationStack {
            List {

                Section("Notifications") {
                    Toggle("Notify when the session is about to expire", isOn: $notificationManager.shouldNotifyToggleValue)
                        .font(.body)
                        .disabled(!notificationManager.isShouldNotifyToggleEnabled)
                    VStack {
                        if notificationManager.shouldShowNotificationsDisabledMessage {
                            Text("""
                                Notifications can be enabled here only if notifications are enabled in: 'Settings > Notifications > \(appName)'
                                """)
                        } else {
                            Text("""
                                If enabled, notifications are shown before and at expiry of the VPN session.
                                """)
                        }
                    }
                    .font(.body)
                }

                if isCheckingForUpdatesAllowed {
                    Section("Updates") {
                        Toggle("Automatically check for updates", isOn: $shouldAutomaticallyCheckForUpdates)
                            .font(.body)
                        Text("If enabled, the app informs you if an update is left uninstalled for more than a month")
                    }
                }

                Section("Logs") {
                    NavigationLink {
                        LogView(title: "Application Log") {
                            getAppLog()
                        }
                    } label: {
                        Text("Application Log")
                            .font(.body)
                    }
                    NavigationLink {
                        LogView(title: "Common Library Log") {
                            EduVPNCommon.shared.getLog()
                        }
                    } label: {
                        Text("Common Library Log")
                            .font(.body)
                    }
                    NavigationLink {
                        LogView(title: "Connection Log") {
                            await tunnelManager?.getConnectionLog()
                        }
                    } label: {
                        Text("Connection Log")
                            .font(.body)
                    }
                }

                Section("About") {
                    HStack {
                        Text(self.appName)
                            .font(.body)
                        Spacer()
                        Text(self.appVersionString)
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    Text(
                    """
                    For license information, please see the source code at:
                    https://codeberg.org/eduVPN/apple/
                    """
                    )
                    .font(.caption)
                    Button {
                        isSettingsShown.wrappedValue = false
                        self.onViewPrivacyStatementClicked()
                    } label: {
                        HStack {
                            Spacer()
                            Text("View Privacy Statement")
                                .font(.body)
                            Spacer()
                        }
                    }
                }

                Section("Reset") {
                    Button {
                        isSettingsShown.wrappedValue = false
                        self.onResetClicked()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Reset Application")
                                .font(.body)
                                .foregroundColor(.red)
                            Spacer()
                        }
                    }
                    Text("Resetting the app removes all user data and resets preferences.")
                        .font(.body)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Settings")
                        .font(.headline)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        isSettingsShown.wrappedValue = false
                    }
                }
            }

        }
    }
    #endif

    func getAppLog() -> String? {
        if let appLogURL = self.logger.logFileURL {
            return (try? String(contentsOf: appLogURL)) ?? ""
        }
        return nil
    }

    #if os(macOS)
    func showEduVPNCommonLog() {
        let log = EduVPNCommon.shared.getLog()
        showLog(log, tempFileName: "common.log")
    }

    func showTunnelLog() {
        Task {
            let log = await tunnelManager?.getConnectionLog()
            showLog(log, tempFileName: "connection.log")
        }
    }

    func showAppLog() {
        let log = getAppLog()
        showLog(log, tempFileName: "application.log")
    }

    private func showLog(_ log: String?, tempFileName: String) {
        let fileManager = FileManager.default
        guard let documentDir = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            isLogUnavailableAlertShown = true
            return
        }
        guard let data = log?.data(using: .utf8) else {
            isLogUnavailableAlertShown = true
            return
        }
        let tmpDir = documentDir.appendingPathComponent("tmp")
        let logPath = tmpDir.appendingPathComponent(tempFileName)
        do {
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            try data.write(to: logPath, options: [.atomic])
        } catch {
            logger.log("Error: \(#function): \(error)")
        }
        NSWorkspace.shared.open(logPath)
    }
    #endif
}

#if os(iOS)
struct LogView: View {
    private var title: String
    private var logLoader: () async -> String?

    @State private var log: String = ""
    @State private var isLoading: Bool = true

    @Namespace var topId
    @Namespace var bottomId
    @Namespace var textId

    init(title: String, logLoader: @escaping () async -> String?) {
        self.title = title
        self.logLoader = logLoader
    }

    var body: some View {
        ZStack {
            if isLoading {
                ProgressView()
                    .progressViewStyle(.circular)
            } else {
                VStack {
                    VStack {
                        TextEditor(text: .constant(self.log))
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .id(textId)
                            .textSelection(.enabled)
                            .controlSize(.large)
                    }
                }
            }
        }
        .onAppear {
            isLoading = true
            Task {
                log = await self.logLoader() ?? "Empty log"
                isLoading = false
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
            }
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: self.log) {
                    Image(systemName: "square.and.arrow.up")
                        .imageScale(.large)
                }
            }
        }
        .interactiveDismissDisabled()
    }
}
#endif
