//
//  UserDefaultsKeys.swift
//  EduVPN
//

struct UserDefaultsKeys {
    public static let forceTCPDefaultsKey = "force_tcp"
    public static let shouldNotifyBeforeSessionExpiryKey = "shouldNotifyBeforeSessionExpiry"
    public static let hasAskedUserOnNotifyBeforeSessionExpiryKey = "hasAskedUserOnNotifyBeforeSessionExpiry"
    public static let isPrivacyDisclaimerAcceptedKey = "isPrivacyDisclaimerAccepted"
#if os(macOS)
    public static let showInStatusBarKey = "showInStatusBar"
    public static let isStatusItemInColorKey = "isStatusItemInColor"
    public static let showInDockKey = "showInDock"
    public static let launchAtLoginKey = "launchAtLogin"
#endif
}

