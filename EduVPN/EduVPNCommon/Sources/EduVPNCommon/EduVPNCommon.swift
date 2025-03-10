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

func appStorageURL() -> URL? {
    let appBundleId: String = Bundle.main.bundleIdentifier ?? ""
    var storageURL = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
    #if os(macOS)
    storageURL?.appendPathComponent(appBundleId)
    #endif

    return storageURL
}

func eduVPNCommonConfigStorageURL() -> URL? {
    appStorageURL()?.appendingPathComponent("eduvpn_common")
}

func eduVPNCommonTokenStorageURL() -> URL? {
    appStorageURL()?.appendingPathComponent("tokens")
}

@MainActor
public class EduVPNCommon {
    public static let shared = EduVPNCommon()

    public var delegate: EduVPNCommonOAuthDelegate? = nil

    private let backgroundQueue = DispatchQueue(label: "EduVPNCommonBackgroundQueue", qos: .background)

    public let clientId: String

    public enum ServerType: String {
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

        init(_ interfaceServerType: CEduVPNCommon.ServerType) {
            switch interfaceServerType {
            case ServerTypeInstituteAccess: self = .instituteAccess
            case ServerTypeSecureInternet: self = .secureInternet
            case ServerTypeCustom: self = .custom
            default: self = .custom
            }
        }

        public var description: String {
            switch self {
            case .instituteAccess: "Institute Access"
            case .secureInternet: "Secure Internet"
            case .custom: "Custom Servers"
            }
        }
    }

    struct OAuthStartedData: Codable {
        // {"cookie": x, "data": url}
        let cookie: UInt
        let data: String
        var oAuthURL: URL? { URL(string: data) }
    }

    nonisolated(unsafe) let tokenSetter: @convention(c) (UnsafePointer<CChar>?, Int32, UnsafePointer<CChar>?) -> () = {
        serverIdCStr, serverTypeRawValue, tokensCStr in

        guard let serverIdCStr = serverIdCStr else { return }
        let serverId = String(cString: serverIdCStr)
        let serverType = ServerType(CEduVPNCommon.ServerType(UInt32(serverTypeRawValue)))
        guard let tokensCStr = tokensCStr else { return }
        let tokensJSON = String(cString: tokensCStr)
        guard let tokensJSONData = tokensJSON.data(using: .utf8) else { return }
        var tokenStorageDirectoryURL = eduVPNCommonTokenStorageURL()?.appendingPathComponent(serverType.rawValue)

        if let tokenStorageDirectoryURL = tokenStorageDirectoryURL {

            // Create the directory to hold the encrypted tokens file
            let fileManager = FileManager.default
            let isDirectoryExists: Bool = {
                var isDirectory: ObjCBool = false
                if fileManager.fileExists(atPath: tokenStorageDirectoryURL.path, isDirectory: &isDirectory) {
                    if isDirectory.boolValue == true {
                        return true
                    } else {
                        try? fileManager.removeItem(at: tokenStorageDirectoryURL)
                        return false
                    }
                } else {
                    return false
                }
            }()
            if !isDirectoryExists {
                do {
                    try fileManager.createDirectory(at: tokenStorageDirectoryURL, withIntermediateDirectories: true)
                } catch {
                    NSLog("Error creating directory \(tokenStorageDirectoryURL): \(error)")
                }
            }

            // Encrypt the tokens
            guard let encryptedData = try? Crypto.shared.encrypt(data: tokensJSONData) else { return }

            // Write the encrypted tokens to file
            let percentEncodedId = serverId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "invalid_server_id"
            var tokenStorageFileURL = tokenStorageDirectoryURL.appendingPathComponent("\(percentEncodedId).bin")
            do {
                try encryptedData.write(to: tokenStorageFileURL, options: [.atomic])
            } catch {
                NSLog("Error writing encrypted tokens to file \(tokenStorageFileURL): \(error)")
            }
        }

        return
    }

    nonisolated(unsafe) let tokenGetter: @convention(c) (UnsafePointer<CChar>?, Int32, UnsafeMutablePointer<CChar>?, Int) -> () = {
        serverIdCStr, serverTypeRawValue, out, len in
        var serverId: String? = nil
        if let serverIdCStr = serverIdCStr {
            serverId = String(cString: serverIdCStr)
        }
        if let serverId = serverId {
            let serverType = ServerType(CEduVPNCommon.ServerType(UInt32(serverTypeRawValue)))
            let percentEncodedId = serverId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "invalid_server_id"
            var tokenStorageFileURL = eduVPNCommonTokenStorageURL()?
                .appendingPathComponent(serverType.rawValue)
                .appendingPathComponent("\(percentEncodedId).bin")
            if let tokenStorageFileURL = tokenStorageFileURL {
                do {
                    let encryptedData = try Data(contentsOf: tokenStorageFileURL)
                    let decryptedData = try Crypto.shared.decrypt(data: encryptedData)
                    if let decryptedData = decryptedData, len >= decryptedData.count {
                        decryptedData.copyBytes(to: UnsafeMutableRawBufferPointer(start: out, count: Int(len)))
                    }
                } catch {
                    NSLog("Error reading and decrypting tokens from file \(tokenStorageFileURL): \(error)")
                }
            }
        }

    }

    #if DEBUG
    let debug: Int32 = 1
    #else
    let debug: Int32 = 0
    #endif

    init() {
        let appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown version"
        let eduVPNCommonConfigStoragePath: String = eduVPNCommonConfigStorageURL()?.path ?? ""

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
        setTokenHandlers()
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

    private func setTokenHandlers() {
        if let retCStr = SetTokenHandler(self.tokenGetter, self.tokenSetter) {
            let retStr = String(cString: retCStr)
            NSLog("SetTokenHandler said: \(retStr)")
        }
        NSLog("SetTokenHandler finished")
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

    public struct Profile: Decodable, Sendable {
        let displayName: [String:String]?
        let isDefaultGateway: Bool
        let priority: Int

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case isDefaultGateway = "default_gateway"
            case priority
        }
    }

    public struct Profiles: Decodable, Sendable {
        let map: [String:Profile]?
        let current: String
    }

    public struct Tokens: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresAt: Int64

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresAt = "expires_at"
        }
    }

    public struct SimpleServerData: Decodable, Sendable {
        public let displayName: [String: String]?
        public let identifier: String
        public let profiles: Profiles

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case identifier
            case profiles
        }
    }

    public struct InsituteAccessServerData: Decodable, Sendable {
        public let displayName: [String: String]?
        public let identifier: String
        public let profiles: Profiles
        public let supportContacts: [String]?
        public let isDelisted: Bool

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case identifier
            case profiles
            case supportContacts = "support_contacts"
            case isDelisted = "delisted"
        }
    }

    public struct SecureInternetServerData: Decodable, Sendable {
        public let displayName: [String: String]?
        public let identifier: String
        public let profiles: Profiles
        public let countryCode: String
        public let locations: [String]?
        public let supportContacts: [String]?
        public let isDelisted: Bool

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

    public struct Servers: Decodable, Sendable {
        public let instituteAccessServers: [InsituteAccessServerData]?
        public let secureInternetServer: SecureInternetServerData?
        public let customServers: [SimpleServerData]?

        enum CodingKeys: String, CodingKey {
            case instituteAccessServers = "institute_access_servers"
            case secureInternetServer = "secure_internet_server"
            case customServers = "custom_servers"
        }
    }
}
