//
//  AppDataRemover.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import Foundation
import CoreData

class AppDataRemover {
    static func removeAllData() {
        removeAppData()
        resetPreferences()
    }

    static func appStorageURL() -> URL? {
        let appBundleId: String = Bundle.main.bundleIdentifier ?? ""
        var storageURL = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                      in: .userDomainMask,
                                                      appropriateFor: nil, create: true)
        #if os(macOS)
        storageURL?.appendPathComponent(appBundleId)
        #endif

        return storageURL
    }

    static func removeAppData() {
        let coreDataDbURL = NSPersistentContainer.defaultDirectoryURL()
        removeContentsOfDirectory(at: coreDataDbURL, where: { url in
            url.isFileURL && url.pathExtension.starts(with: "sqlite")
        })

        if let storageURL = appStorageURL() {
            removeContentsOfDirectory(at: storageURL, where: { url in
                url.lastPathComponent == "AddedServers" ||
                url.lastPathComponent == "eduvpn_common" ||
                url.lastPathComponent == "tokens"
            })
        }
    }

    private static func removeContentsOfDirectory(at directoryURL: URL, where condition: (URL) -> Bool) {
        let fileManager = FileManager.default
        let enumerator = fileManager.enumerator(
            at: directoryURL, includingPropertiesForKeys: nil,
            options: [.skipsSubdirectoryDescendants])
        while let url = enumerator?.nextObject() as? URL {
            if condition(url) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    static func resetPreferences() {
        for userDefaultKey in UserDefaultsKeys.allCases {
            UserDefaults.standard.removeObject(forKey: userDefaultKey.rawValue)
        }
    }
}
