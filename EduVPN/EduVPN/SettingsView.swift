//
//  SettingsView.swift
//  EduVPN
//

import EduVPNCommon
import SwiftUI

struct SettingsView: View {
    private let isSettingsShown: Binding<Bool>
    private let tunnelManager: TunnelManager?
    @ObservedObject var notificationManager: NotificationManager
    private let onResetClicked: () -> Void

    @AppStorage(UserDefaultsKeys.shouldNotifyBeforeSessionExpiryKey.rawValue) private var shouldNotify = false

    #if os(macOS)
    @AppStorage(UserDefaultsKeys.showInStatusBarKey.rawValue) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey.rawValue) private var isStatusItemInColor: Bool = false
    @AppStorage(UserDefaultsKeys.showInDockKey.rawValue) private var showInDock: Bool = true
    @AppStorage(UserDefaultsKeys.launchAtLoginKey.rawValue) private var launchAtLogin: Bool = false
    #endif

    @State private var isResetAppPopoverShown: Bool = false
    @State private var isLogUnavailableAlertShown: Bool = false

    private let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"

    init(isSettingsShown: Binding<Bool>, tunnelManager: TunnelManager?,
         notificationManager: NotificationManager, onResetClicked: @escaping () -> Void) {
        self.isSettingsShown = isSettingsShown
        self.tunnelManager = tunnelManager
        self.notificationManager = notificationManager
        self.onResetClicked = onResetClicked
    }

    var body: some View {
        NavigationStack {
            VStack {
                #if os(macOS)
                Text("Settings")
                    .font(.headline)
                #endif
                Divider()
                    .padding(.top)
                    .padding(.bottom, 5)
                VStack(alignment: .leading) {
                    Toggle("Notify when the session is about to expire", isOn: $shouldNotify)
                        .onChange(of: shouldNotify) { shouldNotify in
                            if shouldNotify {
                                Task {
                                    let isAuthorized = await notificationManager.enableSessionExpiryNotifications()
                                    if isAuthorized {
                                        notificationManager.shouldShowNotificationsDisabledMessage = false
                                    } else {
                                        self.shouldNotify = false
                                    }
                                }
                            }
                        }
                    VStack {
                        if notificationManager.shouldShowNotificationsDisabledMessage {
                            Text("""
                      Notifications for this app seem to be disabled in macOS Settings.
                      Please enable notifications in 'System Preferences > Notifications > \(appName)' before enabling notifications here.
                      """)
                        } else {
                            Text("""
                      When enabling, if you see a notification about this app's notifications at the top-right of the screen, please click on \"Options > Allow\" in that notification to allow notifications from this app.
                      """)
                        }
                    }
                    .font(.caption)
                    .frame(minHeight: 60)
#if os(macOS)
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Text("Connection Log")
                        Spacer()
                        Button("View Log") {
                            showTunnelLog()
                        }
                    }
                    HStack {
                        Text("Common Library Log")
                        Spacer()
                        Button("View Log") {
                            showEduVPNCommonLog()
                        }
                    }
#endif
#if os(macOS)
                    Divider()
                        .padding(.vertical, 5)
                    HStack {
                        Toggle("Show in status bar", isOn: $showInStatusBar)
                        Picker("", selection: $isStatusItemInColor) {
                            Text("in grayscale").tag(false)
                            Text("in color").tag(true)
                        }
                    }
                    Toggle("Show in dock", isOn: $showInDock)
                    // Toggle("Launch at login", isOn: $launchAtLogin)
#endif
                    Divider()
                        .padding(.vertical, 5)
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Reset Application")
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
                    }
                    /*Divider()
                     .padding(.vertical, 5)
                     HStack {
                     Text("Privacy Statement")
                     Spacer()
                     Button("View") {
                     print("view privacy statement clicked")
                     }
                     }*/
                    #if os(iOS)
                    Spacer()
                    #endif
                }
            }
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
        .alert("Log is unavailable", isPresented: $isLogUnavailableAlertShown, actions: { })
    }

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

    private func showLog(_ log: String?, tempFileName: String) {
        #if os(macOS)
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
        #elseif os(iOS)
        print("Unimplemented") // FIXME
        #endif
    }
}
