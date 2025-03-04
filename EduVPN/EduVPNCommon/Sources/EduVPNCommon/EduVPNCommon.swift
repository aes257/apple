// The Swift Programming Language
// https://docs.swift.org/swift-book

import CEduVPNCommon
import Foundation

public enum EduVPNCommonError: Error {
    case error(String)
}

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

    public let clientId: String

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

        var eduVPNCommonStorageURL = appStorageURL
        eduVPNCommonStorageURL?.appendPathComponent("eduvpn_common")

        var eduVPNCommonConfigStorageURL = eduVPNCommonStorageURL
        eduVPNCommonConfigStorageURL?.appendPathComponent("config_and_state")

        var eduVPNCommonTokenStorageURL = eduVPNCommonStorageURL
        eduVPNCommonTokenStorageURL?.appendPathComponent("tokens")

        if let eduVPNCommonTokenStorageURL = eduVPNCommonTokenStorageURL {
            try? FileManager.default.createDirectory(at: eduVPNCommonTokenStorageURL,
                                                     withIntermediateDirectories: true)
        }

        let eduVPNCommonConfigStoragePath: String = eduVPNCommonConfigStorageURL?.path ?? ""

        #if os(macOS)
        let clientIdKey = "EDUVPN_CLIENT_ID_MACOS"
        #elseif os(iOS)
        let clientIdKey = "EDUVPN_CLIENT_ID_IOS"
        #endif

        guard let clientId = (Bundle.main.infoDictionary?[clientIdKey] as? String) else {
            fatalError("\(clientIdKey) is not configured in xcconfig")
        }

        self.clientId = clientId
        register(name: clientId, version: appVersion, configDirectory: eduVPNCommonConfigStoragePath)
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

    public func listServers() async throws -> Servers {
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                let ret = ServerList()
                let jsonString = (ret.r0 == nil) ? nil : String(cString: ret.r0)
                let errorString = (ret.r1 == nil) ? "" : String(cString: ret.r1)
                NSLog("json string = \(jsonString)")
                NSLog("error string = \(errorString)")
                if errorString.isEmpty {
                    if let jsonData = jsonString?.data(using: .utf8) {
                        do {
                            let servers = try JSONDecoder().decode(Servers.self, from: jsonData)
                            continuation.resume(returning: servers)
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    } else {
                        NSLog("No json data received")
                    }
                } else {
                    continuation.resume(throwing: EduVPNCommonError.error(errorString))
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

extension EduVPNCommon {

    public struct Profile: Decodable {
        let displayName: [String:String]?
        let isDefaultGateway: Bool
        let priority: Int

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case isDefaultGateway = "default_gateway"
            case priority
        }
    }

    public struct Profiles: Decodable {
        let map: [String:Profile]?
        let current: String
    }

    public struct SimpleServerData: Decodable {
        let displayName: [String: String]?
        let identifier: String
        let profiles: Profiles

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case identifier
            case profiles
        }
    }

    public struct InsituteAccessServerData: Decodable {
        let displayName: [String: String]?
        let identifier: String
        let profiles: Profiles
        let supportContacts: [String]?
        let isDelisted: Bool

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case identifier
            case profiles
            case supportContacts = "support_contacts"
            case isDelisted = "delisted"
        }
    }

    public struct SecureInternetServerData: Decodable {
        let displayName: [String: String]?
        let identifier: String
        let profiles: Profiles
        let countryCode: String
        let locations: [String]?
        let supportContacts: [String]?
        let isDelisted: Bool

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case identifier
            case profiles
            case countryCode = "country_code"
            case locations
            case supportContacts = "support_contacts"
            case isDelisted = "delisted"
        }
    }

    public struct Servers: Decodable {
        let instituteAccessServers: [InsituteAccessServerData]?
        let secureInternetServer: SecureInternetServerData?
        let customServers: [SimpleServerData]?

        enum CodingKeys: String, CodingKey {
            case instituteAccessServers = "institute_access_servers"
            case secureInternetServer = "secure_internet_server"
            case customServers = "custom_servers"
        }
    }
}
