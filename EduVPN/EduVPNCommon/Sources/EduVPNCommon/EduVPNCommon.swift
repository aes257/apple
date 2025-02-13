// The Swift Programming Language
// https://docs.swift.org/swift-book

import CEduVPNCommon
import Foundation

#if os(iOS)
func parseAddServerResponseiOS(_ string: String) -> (UInt, URL)? {
    if let data = string.data(using: .utf8),
       let decoded = try? JSONDecoder().decode(EduVPNCommon.OAuthStartedData.self, from: data),
       let oAuthURL = decoded.oAuthURL {
        return (decoded.cookie, oAuthURL)
    }
    return nil
}
#endif

func stateCB(_ oldState: Int32, _ newState: Int32, _ context: UnsafeMutableRawPointer?) -> Int32 {
    NSLog("stateCB oldState \(oldState) newState \(newState)")
    var contextString: String? = nil
    if let ptr = context?.assumingMemoryBound(to: CChar.self) {
        contextString = String(cString: ptr)
    }
    NSLog("        context: \(contextString)")
    Task {
        let eduVPNCommon = await EduVPNCommon.shared
        guard let delegate = await eduVPNCommon.delegate else {
            return
        }
        switch FSMState(UInt32(newState)) {
        case StateOAuthStarted:
            #if os(macOS)
            if let url = URL(string: contextString ?? "") {
                delegate.openOAuthURL(url)
            }
            #elseif os(iOS)
            if let (cookie, url) = parseAddServerResponseiOS(contextString ?? "") {
                if let callbackURL = await delegate.openOAuthURL(url) {
                    await eduVPNCommon.cookieReply(cookie: cookie, reply: callbackURL.absoluteString)
                }
            }
            #endif
        default:
            break
        }
    }
    return 1
}

public protocol EduVPNCommonOAuthDelegate: Sendable {
    #if os(macOS)
    func openOAuthURL(_ url: URL)
    #elseif os(iOS)
    func openOAuthURL(_ url: URL) async -> URL?
    #endif
}

@MainActor
public class EduVPNCommon {
    public static let shared = EduVPNCommon()

    public var delegate: EduVPNCommonOAuthDelegate? = nil

    private let backgroundQueue = DispatchQueue(label: "EduVPNCommonBackgroundQueue", qos: .background)

    public enum ServerType {
        case instituteAccess
        case secureInternet
        case custom

        internal var interfaceServerType: CEduVPNCommon.ServerType {
          switch self {
          case .instituteAccess: return ServerTypeUnknown
          case .secureInternet: return ServerTypeSecureInternet
          case .custom: return ServerTypeCustom
          }
        }
    }

    struct OAuthStartedData: Codable {
        // {"cookie": x, "data": url}
        let cookie: UInt
        let data: String
        var oAuthURL: URL? { URL(string: data) }
    }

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
                    if let retCStr = RegisterShim(nameCStr, versionCStr, configDirectoryCStr, stateCB, debug) {
                        let retStr = String(cString: retCStr)
                        NSLog("RegisterShim said: \(retStr)")
                    }
                    NSLog("Register finished")
                }
            }
        }
    }

    public func addServer(serverType: ServerType, url: URL) async throws {
        let cookie = CookieNew()
        let serverURLString = url.absoluteString
        let interfaceServerType = serverType.interfaceServerType
        return await withCheckedContinuation { continuation in
            backgroundQueue.async {
                serverURLString.withCString { serverURLCStr in
                    if let retCStr = AddServerShim(cookie, Int32(interfaceServerType.rawValue), serverURLCStr) {
                        let retStr = String(cString: retCStr)
                        NSLog("AddServerShim said: \(retStr)")
                    }
                    NSLog("AddServer finished")
                    continuation.resume()
                }
            }
        }
    }

    fileprivate func cookieReply(cookie: UInt, reply: String) {
        CookieReplyShim(cookie, reply)
    }

    public func deregister() {
        Deregister()
    }
}
