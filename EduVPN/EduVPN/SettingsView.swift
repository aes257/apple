//
//  SettingsView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct SettingsView: View {
    private let isSettingsShown: Binding<Bool>
    private let tunnelManager: TunnelManager?
    let notificationManager: NotificationManager
    private let onResetClicked: () -> Void
    private let onViewPrivacyStatementClicked: () -> Void

    @AppStorage(UserDefaultsKeys.shouldNotifyBeforeSessionExpiryKey.rawValue) private var shouldNotify = false

    #if os(macOS)
    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey.rawValue) private var isStatusItemInColor: Bool = false
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true
    @AppStorage(UserDefaultsKeys.launchAtLoginKey.rawValue) private var launchAtLogin: Bool = false
    #endif

    @State private var isResetAppPopoverShown: Bool = false
    @State private var isLogUnavailableAlertShown: Bool = false

    #if os(macOS)
    var textFont: Font = .custom("OpenSans-Regular", size: 13, relativeTo: .body)
    var boldTextFont: Font = .custom("OpenSans-Bold", size: 13, relativeTo: .body)
    var smallTextFont: Font = .custom("OpenSans-Regular", size: 12, relativeTo: .caption)
    #elseif os(iOS)
    var textFont: Font = .custom("OpenSans-Regular", size: 16, relativeTo: .body)
    var boldTextFont: Font = .custom("OpenSans-Bold", size: 15, relativeTo: .body)
    var smallTextFont: Font = .custom("OpenSans-Regular", size: 14, relativeTo: .caption)
    #endif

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
        self.notificationManager = notificationManager
        self.logger = logger
        self.onResetClicked = onResetClicked
        self.onViewPrivacyStatementClicked = onViewPrivacyStatementClicked

        self.appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"

        let shortVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
        let bundleVersion = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
        self.appVersionString = "\(shortVersion) (\(bundleVersion))"

        if shouldNotify {
            Task {
                _ = await notificationManager.enableSessionExpiryNotifications()
            }
        }
    }

    #if os(macOS)
    var body: some View {
        NavigationStack {
            VStack {
                Text("Settings")
                    .font(boldTextFont)
                Divider()
                    .padding(.top)
                    .padding(.bottom, 5)
                VStack(alignment: .leading) {
                    Toggle("Notify when the session is about to expire", isOn: $shouldNotify)
                        .font(textFont)
                        .padding(.horizontal)
                        .disabled(tunnelManager?.connectionStatus != .invalid && tunnelManager?.connectionStatus != .disconnected)
                        .onChange(of: shouldNotify) { shouldNotify in
                            NSLog("shouldNotify changed to: \(shouldNotify)")
                            if shouldNotify {
                                Task {
                                    _ = await notificationManager.enableSessionExpiryNotifications()
                                }
                            }
                        }
                    VStack {
                        Text(notificationManager.shouldShowNotificationsDisabledMessage ?
                            """
                            Notifications for this app seem to be disabled in Settings.
                            Please enable notifications in 'System Settings > Notifications > \(appName)'
                            before enabling notifications here.
                            """
                             :
                            """
                            When enabling, if you see a notification about this app's notifications at
                            the top-right of the screen, please click on \"Options > Allow\" in that
                            notification to allow notifications from this app.
                            """
                        )
                        .font(smallTextFont)
                        .padding()
                    }
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Text("Application Log")
                            .font(textFont)
                        Spacer()
                        Button("View Log") {
                            showAppLog()
                        }
                    }
                    HStack {
                        Text("Common Library Log")
                            .font(textFont)
                        Spacer()
                        Button("View Log") {
                            showEduVPNCommonLog()
                        }
                    }
                    HStack {
                        Text("Connection Log")
                            .font(textFont)
                        Spacer()
                        Button("View Log") {
                            showTunnelLog()
                        }
                    }
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Toggle("Show in status bar", isOn: $showInStatusBar)
                            .font(textFont)
                        Picker("", selection: $isStatusItemInColor) {
                            Text("in grayscale").tag(false)
                            Text("in color").tag(true)
                        }
                    }
                    Toggle("Show in dock", isOn: $showInDock)
                        .font(textFont)
                    // Toggle("Launch at login", isOn: $launchAtLogin)
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Text("Reset Application")
                            .font(textFont)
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
                    Toggle("Notify when the session is about to expire", isOn: $shouldNotify)
                        .font(textFont)
                        .disabled(tunnelManager?.connectionStatus != .invalid && tunnelManager?.connectionStatus != .disconnected)
                        .onChange(of: shouldNotify) { shouldNotify in
                            NSLog("shouldNotify changed to: \(shouldNotify)")
                            if shouldNotify {
                                Task {
                                    _ = await notificationManager.enableSessionExpiryNotifications()
                                }
                            }
                        }
                    Text(
                        notificationManager.shouldShowNotificationsDisabledMessage ?
                            """
                            Please enable notifications
                             in 'System Settings > Notifications > \(appName)' before enabling notifications here.
                            """
                        :
                            """
                            When enabling, you may see a system prompt asking you to enable notifications for this app.
                            """
                    )
                    .font(smallTextFont)
                }

                Section("Logs") {
                    NavigationLink {
                        LogView(title: "Application Log") {
                            getAppLog()
                        }
                    } label: {
                        Text("Application Log")
                            .font(textFont)
                    }
                    NavigationLink {
                        LogView(title: "Common Library Log") {
                            EduVPNCommon.shared.getLog()
                        }
                    } label: {
                        Text("Common Library Log")
                            .font(textFont)
                    }
                    NavigationLink {
                        LogView(title: "Connection Log") {
                            await tunnelManager?.getConnectionLog()
                        }
                    } label: {
                        Text("Connection Log")
                            .font(textFont)
                    }
                }

                Section("About") {
                    HStack {
                        Text(self.appName)
                            .font(textFont)
                        Spacer()
                        Text(self.appVersionString)
                            .font(textFont)
                            .foregroundColor(.secondary)
                    }
                    Text(
                    """
                    For license information, please see the source code at:\n
                    https://codeberg.org/eduVPN/apple/
                    """
                    )
                    .font(smallTextFont)
                    Button {
                        isSettingsShown.wrappedValue = false
                        self.onViewPrivacyStatementClicked()
                    } label: {
                        HStack {
                            Spacer()
                            Text("View Privacy Statement")
                                .font(textFont)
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
                                .font(textFont)
                                .foregroundColor(.red)
                            Spacer()
                        }
                    }
                    Text("Resetting the app removes all user data and resets preferences.")
                        .font(smallTextFont)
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
            NSLog("Error: \(error)")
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
                    ScrollViewReader { proxy in
                        Button {
                            proxy.scrollTo(textId, anchor: .top)
                        } label: {
                            Image(systemName: "arrow.up.square")
                                .frame(height: 44)
                        }
                        .controlSize(.large)
                        ScrollView {
                                Text(self.log)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(nil)
                                    .id(textId)
                                    .textSelection(.enabled)
                        }
                        Button {
                            proxy.scrollTo(textId, anchor: .bottom)
                        } label: {
                            Image(systemName: "arrow.down.square")
                                .frame(height: 44)
                        }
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
        }
        .interactiveDismissDisabled()
    }
}
#endif
