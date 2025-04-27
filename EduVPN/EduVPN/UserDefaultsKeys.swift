//
//  UserDefaultsKeys.swift
//  EduVPN
//

enum UserDefaultsKeys: String, CaseIterable {
    case forceTCPDefaultsKey = "force_tcp"
    case shouldNotifyBeforeSessionExpiryKey = "shouldNotifyBeforeSessionExpiry"
    case hasAskedUserOnNotifyBeforeSessionExpiryKey = "hasAskedUserOnNotifyBeforeSessionExpiry"
    case isPrivacyDisclaimerAcceptedKey = "isPrivacyDisclaimerAccepted"
#if os(macOS)
    case showInStatusBarKey = "showInStatusBar"
    case isStatusItemInColorKey = "isStatusItemInColor"
    case showInDockKey = "showInDock"
    case launchAtLoginKey = "launchAtLogin"
#endif
}

