//
//  SettingsView.swift
//  EduVPN
//

import SwiftUI

struct SettingsView: View {
    private let isSettingsShown: Binding<Bool>
    @ObservedObject var notificationManager: NotificationManager

    @AppStorage(UserDefaultsKeys.forceTCPDefaultsKey) private var forceTCP = false
    @AppStorage(UserDefaultsKeys.shouldNotifyBeforeSessionExpiryKey) private var shouldNotify = false

    @AppStorage(UserDefaultsKeys.showInStatusBarKey) private var showInStatusBar: Bool = true
    @AppStorage(UserDefaultsKeys.isStatusItemInColorKey) private var isStatusItemInColor: Bool = false
    @AppStorage(UserDefaultsKeys.showInDockKey) private var showInDock: Bool = true
    @AppStorage(UserDefaultsKeys.launchAtLoginKey) private var launchAtLogin: Bool = false

    @State private var isForceTCPPopoverShown: Bool = false
    @State private var isShouldNotifyPopoverShown: Bool = false
    @State private var isResetAppPopoverShown: Bool = false

    private let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? "App"

    init(isSettingsShown: Binding<Bool>, notificationManager: NotificationManager) {
        self.isSettingsShown = isSettingsShown
        self.notificationManager = notificationManager
    }

    var body: some View {
        VStack {
            Text("Settings")
                .font(.headline)
            Divider()
                .padding(.top)
                .padding(.bottom, 5)
            VStack(alignment: .leading) {
                HStack {
                    Toggle("Connect using TCP only", isOn: $forceTCP)
                    Button {
                        isForceTCPPopoverShown.toggle()
                    } label: {
                        Image(systemName: "info.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .popover(isPresented: $isForceTCPPopoverShown) {
                        Text("Changes to this option will take effect from the next connection onwards.")
                            .frame(width: 480)
                            .padding()
                    }
                }
                HStack {
                    Toggle("Notify when the session is about to expire", isOn: $shouldNotify)
                    Button {
                        isShouldNotifyPopoverShown.toggle()
                    } label: {
                        Image(systemName: "info.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .popover(isPresented: $isShouldNotifyPopoverShown) {
                        Text("If enabled, a notification is triggered 1 hour before session expiry, and when the session expires.\n\nWhen enabling, if you see a notification about this app's notifications at the top-right of the screen, please click on \"Options > Allow\" in that notification to allow notifications from this app.")
                        .frame(width: 480)
                        .padding()
                    }
                }
                .onChange(of: shouldNotify) { shouldNotify in
                    if shouldNotify {
                        Task {
                            let isAuthorized = await notificationManager.enableSessionExpiryNotifications()
                            if !isAuthorized {
                                self.shouldNotify = false
                            }
                        }
                    }
                }
                .alert(isPresented: notificationManager.$shouldShowNotificationsDisabledAlert) {
                    Alert(
                        title: Text(
                            String(
                                format: NSLocalizedString(
                                    "Notifications are disabled for %@",
                                    comment: "alert title"),
                                appName)
                        ),
                        message: Text(
                            String(
                                format: NSLocalizedString(
                                    "Please enable notifications for ‘%@’ in System Preferences > Notifications > %@",
                                    comment: "alert detail"),
                                appName, appName)
                        ),
                        dismissButton: .default(Text("OK"))
                    )
                }
                Divider()
                    .padding(.vertical, 5)
                HStack {
                    Text("Connection Log")
                    Spacer()
                    Button("View Log") {
                        print("view log clicked")
                    }
                }
                Divider()
                    .padding(.vertical, 5)
                Toggle("Show in status bar", isOn: $showInStatusBar)
                Toggle("Show in dock", isOn: $showInDock)
                Toggle("Launch at login", isOn: $launchAtLogin)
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
                            print("reset clicked")
                        }
                    }
                }
                Divider()
                    .padding(.vertical, 5)
                HStack {
                    Text("Privacy Statement")
                    Spacer()
                    Button("View") {
                        print("view privacy statement clicked")
                    }
                }
            }
            Divider()
                .padding(.top, 5)
                .padding(.bottom)
            HStack {
                Spacer()
                Button("Done") {
                    isSettingsShown.wrappedValue = false
                }
            }
        }
    }
}
