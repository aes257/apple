//
//  UserDefaultsKeys.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

enum UserDefaultsKeys: String, CaseIterable {
    case forceTCPDefaultsKey = "force_tcp"
    case shouldNotifyBeforeSessionExpiryKey = "shouldNotifyBeforeSessionExpiry"
    case hasAskedUserOnNotifyBeforeSessionExpiryKey = "hasAskedUserOnNotifyBeforeSessionExpiry"
    case isPrivacyDisclaimerAcceptedKey = "isPrivacyDisclaimerAccepted"
    case disableAutoConnectAtLaunchKey = "disableAutoConnectAtLaunch"
    case lastLaunchedAppVersionKey = "lastLaunchedAppVersion"
#if !BUILDING_FOR_DEVELOPER_ID_DISTRIBUTION
    case lastKnownValidUpdate = "lastKnownValidUpdate"
#endif
#if os(macOS)
    case showInStatusBarKey = "showInStatusBar"
    case isStatusItemInColorKey = "isStatusItemInColor"
    case showInDockKey = "showInDock"
    case launchAtLoginKey = "launchAtLogin"
    case hasSystemExtensionBeenEnabledKey = "hasSystemExtensionBeenEnabled"
#endif
    case shouldAutomaticallyCheckForUpdatesKey = "shouldAutomaticallyCheckForUpdates"
    case isCheckingForUpdatesAllowedKey = "isCheckingForUpdatesAllowed"
    case preConfiguredServersKey = "preConfiguredServers"
}
