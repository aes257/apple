// The Swift Programming Language
// https://docs.swift.org/swift-book

import CEduVPNCommon
import Foundation

func stateCB(_ oldState: Int32, _ newState: Int32, _ context: UnsafeMutableRawPointer?) -> Int32 {
    NSLog("stateCB oldState \(oldState) newState \(newState)")
    if let ptr = context?.assumingMemoryBound(to: CChar.self) {
        let contextJSON = String(cString: ptr)
        NSLog("        context: \(contextJSON)")
    }
    return 1
}

@MainActor
public class EduVPNCommon {
    public static let shared = EduVPNCommon()

    #if DEBUG
    let debug: Int32 = 1
    #else
    let debug: Int32 = 0
    #endif

    init() {
        let appBundleId: String = Bundle.main.bundleIdentifier ?? ""
        let appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown version"
        var appStorageURL = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                         in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
        #if os(macOS)
        appStorageURL?.appendPathComponent(appBundleId)
        #endif
        appStorageURL?.appendPathComponent("eduvpn_common")
        let appStoragePath = appStorageURL?.path ?? ""

        #if os(macOS)
        let name = "org.eduvpn.app.macos"
        #elseif os(iOS)
        let name = "org.eduvpn.app.ios"
        #endif
        register(name: name, version: appVersion, configDirectory: appStoragePath)
    }

    private func register(name: String, version: String, configDirectory: String) {
        name.withCString { nameCStr in
            version.withCString { versionCStr in
                configDirectory.withCString { configDirectoryCStr in
                    RegisterShim(nameCStr, versionCStr, configDirectoryCStr, stateCB, debug)
                }
            }
        }
    }

    public func sayHello() {
        NSLog("Hello!")
    }
}
