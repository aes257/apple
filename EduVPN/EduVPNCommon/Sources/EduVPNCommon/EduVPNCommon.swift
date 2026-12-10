//
//  EduVPNCommon.swift
//  EduVPN
//
//  Copyright © 2025 The Commons Conservancy. All rights reserved.
//

import CEduVPNCommon
import Combine
import Foundation

public enum EduVPNCommonError: Error, Equatable, CustomDebugStringConvertible {
    case libeduvpncommonError(EduVPNCommon.LibEduVPNCommonError)
    case JSONParseError(String, String)
    case unexpectedNullJSON
    case stringIsNotUTF8Encoded(String)
    case unknownServerType(UInt32)

    public var debugDescription: String {
        localizedErrorMessage
    }

    public var localizedErrorMessage: String {
        switch self {
            case .libeduvpncommonError(let error):
                return error.message.stringForCurrentLanguage()
            case .JSONParseError(let string, let errorString):
                return "Failed to parse JSON string '\(string)': \(errorString)"
            case .unexpectedNullJSON:
                return "Unexpected null JSON string"
            case .stringIsNotUTF8Encoded(let string):
                return "String '\(string)' is not UTF-8 encoded"
            case .unknownServerType(let type):
                return "Unknown server type '\(type)'"
        }
    }

    public var isIgnorable: Bool {
        switch self {
            case .libeduvpncommonError(let error):
                return error.isMiscellaneous
            default:
                return false
        }
    }
}

private enum EduVPNCommonCallResult<T> {
    case success(T)
    case error(EduVPNCommonError)
}

private func parseJSON<T: Decodable>(_ jsonString: String?, as: T.Type) -> EduVPNCommonCallResult<T> {
    guard let string = jsonString else {
        return .error(EduVPNCommonError.unexpectedNullJSON)
    }
    if let data = string.data(using: .utf8) {
        do {
            let parsedData = try JSONDecoder().decode(T.self, from: data)
            return .success(parsedData)
        } catch {
            return .error(EduVPNCommonError.JSONParseError(string, error.localizedDescription))
        }
    }
    return .error(EduVPNCommonError.stringIsNotUTF8Encoded(string))
}

private func processCallResult(errorCStr: UnsafePointer<CChar>?, ignoreIgnorableError: Bool = true) -> EduVPNCommonCallResult<Void> {
    defer {
        FreeStringShim(errorCStr)
    }
    if let errorCStr = errorCStr {
        let errorString = String(cString: errorCStr)
        if !errorString.isEmpty {
            let parseResult = parseJSON(errorString, as: EduVPNCommon.LibEduVPNCommonError.self)
            switch parseResult {
                case .success(let error):
                    if error.isMiscellaneous {
                        if ignoreIgnorableError {
                            return .success(())
                        } else {
                            return .error(.libeduvpncommonError(error))
                        }
                    }
                    return .error(.libeduvpncommonError(error))
                case .error(let error):
                    return .error(error)
            }
        }
    }
    return .success(())
}

private func processRawCallResult<T>(
    data: T,
    errorCStr: UnsafeMutablePointer<CChar>?) -> EduVPNCommonCallResult<T> {

        defer {
            FreeStringShim(errorCStr)
        }

        let errorString = (errorCStr == nil) ? "" : String(cString: errorCStr!)
        if errorString.isEmpty {
            return .success(data)
        } else {
            let parseResult = parseJSON(errorString, as: EduVPNCommon.LibEduVPNCommonError.self)
            switch parseResult {
                case .success(let error):
                    if error.isMiscellaneous {
                        return .success(data)
                    }
                    return .error(.libeduvpncommonError(error))
                case .error(let error):
                    return .error(error)
            }
        }
}

private func processCallResult<T: Decodable>(
    dataCStr: UnsafeMutablePointer<CChar>?, as: T.Type,
    errorCStr: UnsafeMutablePointer<CChar>?) -> EduVPNCommonCallResult<T> {

        defer {
            FreeStringShim(dataCStr)
            FreeStringShim(errorCStr)
        }

        let jsonString = (dataCStr == nil) ? nil : String(cString: dataCStr!)
        let errorString = (errorCStr == nil) ? "" : String(cString: errorCStr!)
        if errorString.isEmpty {
            return parseJSON(jsonString, as: T.self)
        } else {
            let parseResult = parseJSON(errorString, as: EduVPNCommon.LibEduVPNCommonError.self)
            switch parseResult {
                case .success(let error):
                    if error.isMiscellaneous && jsonString != nil {
                        return parseJSON(jsonString, as: T.self)
                    }
                    return .error(.libeduvpncommonError(error))
                case .error(let error):
                    return .error(error)
            }
        }
}

func stateCB(_ oldState: Int32, _ newState: Int32, _ context: UnsafeMutableRawPointer?) -> Int32 {
    var contextString: String? = nil
    if let ptr = context?.assumingMemoryBound(to: CChar.self) {
        contextString = String(cString: ptr)
    }
    Task {
        let eduVPNCommon = await EduVPNCommon.shared
        guard let delegate = await eduVPNCommon.delegate else {
            fatalError("delegate is not set")
            return
        }

        let newFSMState = FSMState(UInt32(newState))
        let oldFSMState = FSMState(UInt32(oldState))

        NSLog("stateCB: \(oldFSMState) -> \(newFSMState)")

        if oldFSMState != StateOAuthStarted && newFSMState == StateOAuthStarted {
            await eduVPNCommon.setIsAuthInProgress(true)
            delegate.startedAuthenticating()
        }
        if oldFSMState == StateOAuthStarted && newFSMState != StateOAuthStarted {
            await eduVPNCommon.setIsAuthInProgress(false)
            delegate.doneAuthenticating()
        }

        switch newFSMState {
        case StateOAuthStarted:
            if let contextString = contextString {
                let parsedData = parseJSON(contextString, as: EduVPNCommon.OAuthStartedData.self)
                switch parsedData {
                    case .success(let oAuthStartedData):
                        if let oAuthURL = oAuthStartedData.oAuthURL {
                            if let callbackURL = await delegate.openOAuthURL(oAuthURL) {
                                try await eduVPNCommon.cookieReply(
                                    cookie: oAuthStartedData.cookie,
                                    reply: callbackURL.absoluteString
                                )
                            } else {
                                Task {
                                    try await eduVPNCommon.cookieCancel(cookie: oAuthStartedData.cookie)
                                }
                            }
                        }
                    case .error(let error):
                        await delegate.errorWhenHandlingStateTransition(error: error)
                }
            }
        case StateAskProfile:
            if let contextString = contextString,
               let result = try? parseJSON(contextString, as: EduVPNCommon.AskProfileData.self) {
                guard let serverDelegate = await eduVPNCommon.serverDelegate else {
                    fatalError("serverDelegate is not set")
                }
                switch result {
                    case .success(let askProfileData):
                        let profiles = askProfileData.data
                        eduVPNCommon.askProfileSelectionCookie = askProfileData.cookie
                        await serverDelegate.askForProfileSelection(profiles: profiles)
                    case .error(let error):
                        await serverDelegate.errorWhenHandlingStateTransition(error: error)
                }
            }
        case StateAskLocation:
                if let contextString = contextString,
                   let result = try? parseJSON(contextString, as: EduVPNCommon.AskLocationData.self) {
                    guard let serverDelegate = await eduVPNCommon.serverDelegate else {
                        fatalError("serverDelegate is not set")
                    }
                    switch result {
                        case .success(let askLocationData):
                            let countryCodes = askLocationData.data
                            eduVPNCommon.askLocationSelectionCookie = askLocationData.cookie
                            await serverDelegate.askForLocationSelection(countryCodes: countryCodes)
                        case .error(let error):
                            await serverDelegate.errorWhenHandlingStateTransition(error: error)
                    }
                }
        default:
            break
        }
    }
    return 1
}

public protocol EduVPNCommonOAuthDelegate: Sendable {
    func startedAuthenticating()
    func doneAuthenticating()
    func openOAuthURL(_ url: URL) async -> URL?
    func errorWhenHandlingStateTransition(error: EduVPNCommonError)
}

@MainActor
public protocol EduVPNCommonListUpdateDelegate: AnyObject {
    func listNeedsUpdate()
}

@MainActor
public protocol EduVPNCommonServerDelegate: AnyObject, Sendable {
    func askForProfileSelection(profiles: EduVPNCommon.Profiles)
    func askForLocationSelection(countryCodes: [String])
    func errorWhenHandlingStateTransition(error: EduVPNCommonError)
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
    public static var logCallback: ((String) -> Void)? = nil

    public var delegate: EduVPNCommonOAuthDelegate? = nil
    weak public var listUpdateDelegate: EduVPNCommonListUpdateDelegate? = nil
    weak public var serverDelegate: EduVPNCommonServerDelegate? = nil

    private let backgroundQueue = DispatchQueue(label: "EduVPNCommonBackgroundQueue", qos: .utility)

    public let clientId: String
    public let eduVPNCommonConfigStoragePath: String
    public let eduVPNCommonConfigStateFilePath: String

    nonisolated(unsafe) fileprivate var askProfileSelectionCookie: UInt?
    nonisolated(unsafe) fileprivate var askLocationSelectionCookie: UInt?

    public enum ServerType: String, Sendable {
        case instituteAccess
        case secureInternet
        case custom

        internal var interfaceServerType: CEduVPNCommon.ServerType {
          switch self {
          case .instituteAccess: return ServerTypeInstituteAccess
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

        public var serverTypeId: String {
            switch self {
            case .instituteAccess: "IA"
            case .secureInternet: "SI"
            case .custom: "CS"
            }
        }
    }

    struct OAuthStartedData: Codable {
        // {"cookie": x, "data": url}
        let cookie: UInt
        let data: String
        var oAuthURL: URL? { URL(string: data) }
    }

    struct AskProfileData: Decodable {
        let cookie: UInt
        let data: Profiles
    }

    struct AskLocationData: Decodable {
        let cookie: UInt
        let data: [String]
    }

    public enum VPNProtocol: Int8, Decodable {
        case unknown
        case openVPN
        case wireguard
        case wireguardProxy

        public var description: String {
            switch self {
                case .unknown: return "unknown"
                case .openVPN: return "openVPN"
                case .wireguard: return "wireguard"
                case .wireguardProxy: return "wireguardProxy"
            }
        }
    }

    public struct LibEduVPNCommonError: Decodable, Sendable, Equatable {
        public let message: LanguageMappedString
        public let isMiscellaneous: Bool
        enum CodingKeys: String, CodingKey {
            case message
            case isMiscellaneous = "misc"
        }
    }

    public struct VPNConfigInfo: Decodable, Sendable {
        public let config: String
        let vpnProtocolId: UInt32
        public let isDefaultGateway: Bool
        public let shouldFailover: Bool

        enum CodingKeys: String, CodingKey {
            case config
            case vpnProtocolId = "protocol"
            case isDefaultGateway = "default_gateway"
            case shouldFailover = "should_failover"
        }

        public var vpnProtocol: EduVPNCommon.VPNProtocol {
            VPNProtocol(rawValue: Int8(self.vpnProtocolId)) ?? .unknown
        }
    }

    public struct ExpiryTimesInfo: Decodable, Sendable {
        // startTime is the time at which authentication suceeded
        public let startTime: Int64

        // endTime is the time at which the session expires
        public let endTime: Int64

        // buttonTime is the time at which to start showing the renew button in the UI
        public let buttonTime: Int64

        // countdownTime is the time at which to start showing more detailed countdown timer.
        // Before this, show "n days left". After this, show "m minutes s seconds".
        public let countdownTime: Int64

        // notificationTimes is a list of times at which to show notifications that the VPN is about to expire
        public let notificationTimes: [Int64]

        enum CodingKeys: String, CodingKey {
            case startTime = "start_time"
            case endTime = "end_time"
            case buttonTime = "button_time"
            case countdownTime = "countdown_time"
            case notificationTimes = "notification_times"
        }
    }

    public enum ClientConnectionState {
        case main
        case connecting
        case connected
        case disconnecting
        case disconnected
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

        Task.detached {
            await MainActor.run {
                logCallback?("TokenSetter(\(serverId), \(serverType), '\(logMessageForJSONTokens(tokensJSON))')")
            }
        }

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
        var isDecryptedSuccessfully: Bool = false
        if let serverIdCStr = serverIdCStr {
            serverId = String(cString: serverIdCStr)
        }
        let serverType = ServerType(CEduVPNCommon.ServerType(UInt32(serverTypeRawValue)))
        if let serverId = serverId {
            let percentEncodedId = serverId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "invalid_server_id"
            var tokenStorageFileURL = eduVPNCommonTokenStorageURL()?
                .appendingPathComponent(serverType.rawValue)
                .appendingPathComponent("\(percentEncodedId).bin")
            if let tokenStorageFileURL = tokenStorageFileURL {
                if FileManager.default.fileExists(atPath: tokenStorageFileURL.path) {
                    do {
                        let encryptedData = try Data(contentsOf: tokenStorageFileURL)
                        let decryptedData = try Crypto.shared.decrypt(data: encryptedData)
                        if let decryptedData = decryptedData, len >= decryptedData.count {
                            Task.detached {
                                await MainActor.run {
                                    if let jsonString = String(data: decryptedData, encoding: .utf8) {
                                        logCallback?("TokenGetter(\(serverId), \(serverType)) -> '\(logMessageForJSONTokens(jsonString))'")
                                    }
                                }
                            }
                            decryptedData.copyBytes(to: UnsafeMutableRawBufferPointer(start: out, count: Int(len)))
                            isDecryptedSuccessfully = true
                        } else {
                            Task.detached {
                                await MainActor.run {
                                    logCallback?("TokenGetter(\(serverId), \(serverType)) -> decryption failure (encrypted bytes: \(encryptedData.count))")
                                }
                            }
                        }
                    } catch {
                        NSLog("Error: \(error)")
                    }
                }
            }
        }

        if !isDecryptedSuccessfully {
            let emptyString = ""
            let data = emptyString.data(using: .utf8)
            if let data = data, len >= data.count {
                data.copyBytes(to: UnsafeMutableRawBufferPointer(start: out, count: Int(len)))
            }
        }
    }

    #if DEBUG
    let debug: Int32 = 1
    #else
    let debug: Int32 = 0
    #endif

    var currentOperationCookie: UInt?
    var currentAuthenticatingOperationCookie: UInt?
    var currentDiscoverySearchOperationCookie: UInt?
    var currentFailoverTestingOperationCookie: UInt?

    public private(set) var isRegistered = false

    private init() {
        guard let clientId = (Bundle.main.infoDictionary?["EDUVPN_CLIENT_ID"] as? String) else {
            fatalError("EDUVPN_CLIENT_ID is not configured in xcconfig or Info.plist")
        }

        self.clientId = clientId
        let storagePath = eduVPNCommonConfigStorageURL()?.path ?? ""
        self.eduVPNCommonConfigStoragePath = storagePath
        self.eduVPNCommonConfigStateFilePath = storagePath.appending("/state.json")
    }

    @MainActor
    public func register() async {
        let appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown version"
        let localClientId = self.clientId
        let localConfigStoragePath = self.eduVPNCommonConfigStoragePath

        do {
            try await Task.detached(priority: .userInitiated) {
                try self.register(name: localClientId, version: appVersion, configDirectory: localConfigStoragePath)
            }.value
        } catch {
            fatalError("Error registering with libeduvpn-common: \(error)")
        }

        do {
            try setTokenHandlers()
        } catch {
            fatalError("Error setting token handlers with libeduvpn-common: \(error)")
        }
        self.isRegistered = true
    }

    public func getLog() -> String? {
        let logURL = URL(fileURLWithPath: eduVPNCommonConfigStoragePath).appendingPathComponent("log")
        return try? String(contentsOf: logURL)
    }

    private nonisolated func register(name: String, version: String, configDirectory: String) throws {
        try name.withCString { nameCStr in
            try version.withCString { versionCStr in
                try configDirectory.withCString { configDirectoryCStr in
                    let errorCStr = RegisterShim(nameCStr, versionCStr, configDirectoryCStr, stateCB)
                    let result = processCallResult(errorCStr: errorCStr)
                    switch result {
                        case .success(_): return
                        case .error(let error): throw error
                    }
                }
            }
        }
    }

    private func setTokenHandlers() throws {
        let errorCStr = SetTokenHandler(self.tokenGetter, self.tokenSetter)
        let result = processCallResult(errorCStr: errorCStr)
        switch result {
            case .success(_): return
            case .error(let error): throw error
        }
    }

    public func addServer(serverType: ServerType, serverId: String) async throws -> Bool {
        let cookie = CookieNew()
        let interfaceServerType = serverType.interfaceServerType
        self.currentOperationCookie = cookie
        self.setIsAuthInProgress(true)
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                serverId.withCString { serverIdCStr in
                    let errorCStr = AddServerShim(cookie, Int32(interfaceServerType.rawValue), serverIdCStr)
                    let result = processCallResult(errorCStr: errorCStr, ignoreIgnorableError: false)
                    switch result {
                        case .success(_): continuation.resume(returning: true)
                        case .error(let error):
                            if error.isIgnorable {
                                continuation.resume(returning: false)
                            } else {
                                continuation.resume(throwing: error)
                            }
                    }
                    Task {
                        await MainActor.run {
                            self.currentOperationCookie = nil
                            self.setIsAuthInProgress(false)
                        }
                    }
                }
            }
        }
    }

    public func addServerNonInteractively(serverType: ServerType, serverId: String) throws {
        let cookie = CookieNew()
        let interfaceServerType = serverType.interfaceServerType
        self.currentOperationCookie = cookie
        try serverId.withCString { serverIdCStr in
            let errorCStr = AddServerNonInteractiveShim(cookie, Int32(interfaceServerType.rawValue), serverIdCStr)
            let result = processCallResult(errorCStr: errorCStr)
            switch result {
                case .success(_): return
                case .error(let error): throw error
            }
            Task {
                await MainActor.run {
                    self.currentOperationCookie = nil
                }
            }
        }
    }

    public func removeServer(server: Server) throws {
        try server.serverId.withCString { serverIdCStr in
            let errorCStr = RemoveServerShim(Int32(server.serverType.rawValue ?? ServerTypeUnknown.rawValue), serverIdCStr)
            let result = processCallResult(errorCStr: errorCStr)
            switch result {
                case .success(_): return
                case .error(let error): throw error
            }
        }
    }

    public func listServers() async throws -> Servers {
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                let ret = ServerList()
                let result = processCallResult(dataCStr: ret.r0, as: Servers.self, errorCStr: ret.r1)
                switch result {
                    case .success(let servers): continuation.resume(returning: servers)
                    case .error(let error): continuation.resume(throwing: error)
                }
            }
        }
    }

    public func getConfig(serverType: ServerType, serverId: String, shouldPreferTCP: Bool) async throws -> VPNConfigInfo {
        let cookie = CookieNew()
        self.currentOperationCookie = cookie
        let interfaceServerType = serverType.interfaceServerType
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                serverId.withCString { serverIdCStr in
                    let ret = GetConfigShim(cookie, Int32(interfaceServerType.rawValue), serverIdCStr,
                                            shouldPreferTCP ? 1 : 0, 0)
                    let result = processCallResult(dataCStr: ret.r0, as: VPNConfigInfo.self, errorCStr: ret.r1)
                    switch result {
                        case .success(let vpnConfigInfo): continuation.resume(returning: vpnConfigInfo)
                        case .error(let error): continuation.resume(throwing: error)
                    }
                    Task {
                        await MainActor.run {
                            self.currentOperationCookie = nil
                        }
                    }
                }
            }
        }
    }

    public func getExpiryTimes() throws -> ExpiryTimesInfo {
        let ret = ExpiryTimes()
        let result = processCallResult(dataCStr: ret.r0, as: ExpiryTimesInfo.self, errorCStr: ret.r1)
        switch result {
            case .success(let expiryTimesInfo): return expiryTimesInfo
            case .error(let error): throw error
        }
    }

    public func renewSession() async throws -> Bool {
        let cookie = CookieNew()
        self.currentOperationCookie = cookie
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                let errorCStr = RenewSession(cookie)
                let result = processCallResult(errorCStr: errorCStr, ignoreIgnorableError: false)
                switch result {
                    case .success(_): continuation.resume(returning: true)
                    case .error(let error):
                        if error.isIgnorable {
                            continuation.resume(returning: false)
                        } else {
                            continuation.resume(throwing: error)
                        }
                }
            }
        }
    }

    public func cleanup() async throws {
        let cookie = CookieNew()
        self.currentOperationCookie = cookie
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                let errorCStr = Cleanup(cookie)
                let result = processCallResult(errorCStr: errorCStr)
                switch result {
                    case .success(_): continuation.resume(returning: ())
                    case .error(let error): continuation.resume(throwing: error)
                }
                Task {
                    await MainActor.run {
                        self.currentOperationCookie = nil
                    }
                }
            }
        }
    }

    public func setClientConnectionState(_ clientConnectionState: ClientConnectionState) {
        do {
            switch clientConnectionState {
                case .main:
                    if let askProfileSelectionCookie = self.askProfileSelectionCookie {
                        try self.cookieCancel(cookie: askProfileSelectionCookie)
                        self.askProfileSelectionCookie = nil
                    }
                    if let currentOperationCookie = self.currentOperationCookie {
                        try self.cookieCancel(cookie: currentOperationCookie)
                        self.currentOperationCookie = nil
                        self.currentAuthenticatingOperationCookie = nil
                    }
                    try setState(Int32(StateMain.rawValue))
                default:
                    break
            }
        } catch {
            if let error = error as? EduVPNCommonError {
                serverDelegate?.errorWhenHandlingStateTransition(error: error)
            } else {
                NSLog("Unexpected error: \(error)")
            }
        }
    }

    public func setClientGotConfigState() {
        do {
            try setState(Int32(StateGettingConfig.rawValue))
            try setState(Int32(StateGotConfig.rawValue))
        } catch {
            if let error = error as? EduVPNCommonError {
                Task {
                    await serverDelegate?.errorWhenHandlingStateTransition(error: error)
                }
            } else {
                NSLog("Unexpected error: \(error)")
            }
        }
    }

    private func setState(_ state: Int32) throws {
        let errorCStr = SetState(state)
        let result = processCallResult(errorCStr: errorCStr)
        switch result {
            case .success(let expiryTimesInfo): return expiryTimesInfo
            case .error(let error): throw error
        }
    }

    public func getCurrentServer() throws -> Server {
        let ret = CurrentServer()
        let result = processCallResult(dataCStr: ret.r0, as: Server.self, errorCStr: ret.r1)
        switch result {
            case .success(let server): return server
            case .error(let error): throw error
        }
    }

    public func setProfileId(_ profileId: String) throws {
        try profileId.withCString { profileIdCStr in
            let errorCStr = SetProfileIDShim(profileIdCStr)
            let result = processCallResult(errorCStr: errorCStr)
            switch result {
                case .success(_): return
                case .error(let error): throw error
            }
        }
    }

    public func continueFlowAfterProfileSelection(profileId: String) throws {
        if let askProfileSelectionCookie = self.askProfileSelectionCookie {
            try self.cookieReply(cookie: askProfileSelectionCookie, reply: profileId)
            self.askProfileSelectionCookie = nil
        }
    }

    public func continueFlowAfterLocationSelection(countryCode: String) throws {
        if let askLocationSelectionCookie = self.askLocationSelectionCookie {
            try self.cookieReply(cookie: askLocationSelectionCookie, reply: countryCode)
            self.askLocationSelectionCookie = nil
            self.listUpdateDelegate?.listNeedsUpdate()
        }
    }

    fileprivate func cookieReply(cookie: UInt, reply: String) throws {
        let errorCStr = CookieReplyShim(cookie, reply)
        let result = processCallResult(errorCStr: errorCStr)
        switch result {
            case .success(_): return
            case .error(let error): throw error
        }
    }

    fileprivate func cookieCancel(cookie: UInt) throws {
        let errorCStr = CookieCancel(cookie)
        let result = processCallResult(errorCStr: errorCStr)
        switch result {
            case .success(_): return
            case .error(let error): throw error
        }
    }

    public func cancelAuthenticatingOperation() {
        if let cookie = self.currentAuthenticatingOperationCookie {
            NSLog("cancelAuthenticatingOperation: Cancelling cookie \(cookie)")
            do {
                try self.cookieCancel(cookie: cookie)
            } catch {
                if let error = error as? EduVPNCommonError {
                    Task {
                        await serverDelegate?.errorWhenHandlingStateTransition(error: error)
                    }
                } else {
                    NSLog("Unexpected error: \(error)")
                }
            }
        } else {
            NSLog("cancelAuthenticatingOperation: No cookie found to cancel")
            self.setIsAuthInProgress(false)
        }
    }

    public func cancelCurrentOperation() {
        if let cookie = self.currentOperationCookie {
            NSLog("cancelCurrentOperation: Cancelling cookie \(cookie)")
            do {
                try self.cookieCancel(cookie: cookie)
            } catch {
                if let error = error as? EduVPNCommonError {
                    Task {
                        await serverDelegate?.errorWhenHandlingStateTransition(error: error)
                    }
                } else {
                    NSLog("Unexpected error: \(error)")
                }
            }
        } else {
            NSLog("cancelCurrentOperation: No cookie found to cancel")
        }
    }

    public func getDiscoveryServersAndOrganizations(searchQuery: String, isSecureInternetServerAdded: Bool, shouldUseCachedDataOnly: Bool) async throws -> DiscoveryServersAndOrganizations {
        let servers = try await getDiscoveryServers(searchQuery: searchQuery, shouldUseCachedDataOnly: shouldUseCachedDataOnly)
        var organizations: [DiscoveryOrganization] = []
        if !isSecureInternetServerAdded {
            organizations = try await getDiscoveryOrganizations(searchQuery: searchQuery, shouldUseCachedDataOnly: shouldUseCachedDataOnly)
        }
        return DiscoveryServersAndOrganizations(servers: servers, organizations: organizations)
    }

    public func getDiscoveryOrganizations(searchQuery: String, shouldUseCachedDataOnly: Bool) async throws -> [DiscoveryOrganization] {
        let cookie = CookieNew()
        self.currentDiscoverySearchOperationCookie = cookie
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                searchQuery.withCString { searchQueryCStr in
                    let ret = DiscoOrganizationsShim(cookie, shouldUseCachedDataOnly ? 1 : 0, searchQueryCStr)
                    let result = processCallResult(dataCStr: ret.r0, as: DiscoveryOrganizations.self, errorCStr: ret.r1)
                    switch result {
                        case .success(let organizations): continuation.resume(returning: organizations.organizationList ?? [])
                        case .error(let error): continuation.resume(throwing: error)
                    }
                    Task {
                        await MainActor.run {
                            self.currentOperationCookie = nil
                        }
                    }
                }
            }
        }
    }

    public func getDiscoveryServers(searchQuery: String, shouldUseCachedDataOnly: Bool) async throws -> [DiscoveryServer] {
        let cookie = CookieNew()
        self.currentDiscoverySearchOperationCookie = cookie
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                searchQuery.withCString { searchQueryCStr in
                    let ret = DiscoServersShim(cookie, shouldUseCachedDataOnly ? 1 : 0, searchQueryCStr)
                    let result = processCallResult(dataCStr: ret.r0, as: DiscoveryServers.self, errorCStr: ret.r1)
                    switch result {
                        case .success(let servers): continuation.resume(returning: servers.serverList ?? [])
                        case .error(let error): continuation.resume(throwing: error)
                    }
                    Task {
                        await MainActor.run {
                            self.currentOperationCookie = nil
                        }
                    }
                }
            }
        }
    }

    public func cancelDiscoverySearch() throws {
        guard let cookie = currentDiscoverySearchOperationCookie else { return }
        try self.cookieCancel(cookie: cookie)
        self.currentDiscoverySearchOperationCookie = nil
    }

    public func deregister() throws {
        let errorCStr = Deregister()
        let result = processCallResult(errorCStr: errorCStr)
        switch result {
            case .success(_):
                self.isRegistered = false
                return
            case .error(let error): throw error
        }
    }

    public func setSecureInternetLocation(location: String, orgId: String) throws {
        try location.withCString { locationCStr in
            try orgId.withCString { orgIdCStr in
                let ret = SetSecureLocationShim(orgIdCStr, locationCStr)
                let result = processCallResult(errorCStr: ret)
                switch result {
                    case .success(_): return
                    case .error(let error): throw error
                }
            }
        }
    }

    public func startFailover(interfaceAddress: String, mtu: Int, readRxBytes: (@convention(c) () -> Int64)) async throws -> Bool {
        let cookie = CookieNew()
        self.currentFailoverTestingOperationCookie = cookie
        return try await withCheckedThrowingContinuation { continuation in
            backgroundQueue.async {
                interfaceAddress.withCString { interfaceAddressCStr in
                    let retGateway = CalculateGatewayShim(interfaceAddressCStr)
                    let resultGateway = processRawCallResult(data: retGateway.r0, errorCStr: retGateway.r1)
                    let continuationResult: Result<Bool, Error> = {
                        switch resultGateway {
                            case .success(let gateway):
                                let retFailover = StartFailover(cookie, gateway, Int32(mtu), readRxBytes)
                                FreeString(retGateway.r0)
                                let resultFailover = processRawCallResult(data: retFailover.r0, errorCStr: retFailover.r1)
                                switch resultFailover {
                                    case .success(let shouldFailover):
                                        return .success(shouldFailover != 0)
                                    case .error(let error):
                                        return .failure(error)
                                }
                            case .error(let error):
                                return .failure(error)
                        }
                    }()
                    Task {
                        await MainActor.run {
                            self.currentFailoverTestingOperationCookie = nil
                            continuation.resume(with: continuationResult)
                        }
                    }
                }
            }
        }
    }

    public func cancelFailover() throws {
        if let cookie = self.currentFailoverTestingOperationCookie {
            try self.cookieCancel(cookie: cookie)
            self.currentFailoverTestingOperationCookie = nil
        }
    }

    fileprivate func setIsAuthInProgress(_ isAuthInProgress: Bool) {
        if isAuthInProgress {
            self.currentAuthenticatingOperationCookie = self.currentOperationCookie
            delegate?.startedAuthenticating()
        } else {
            self.currentAuthenticatingOperationCookie = nil
            delegate?.doneAuthenticating()
        }
    }
}

extension EduVPNCommon {
    public enum LanguageMappedString: Decodable, Sendable, Equatable {
        case stringForAnyLanguage(String)
        case stringByLanguageTag([String: String])

        public init(_ string: String) {
            self = .stringForAnyLanguage(string)
        }

        public init(_ map: [String: String]) {
            self = .stringByLanguageTag(map)
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let dictionary = try? container.decode([String: String].self) {
                self = .stringByLanguageTag(dictionary)
            } else {
                let string = try container.decode(String.self)
                self = .stringForAnyLanguage(string)
            }
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
                case .stringForAnyLanguage(let string):
                    try container.encode(string)
                case .stringByLanguageTag(let dictionary):
                    try container.encode(dictionary)
            }
        }

        public func stringForCurrentLanguage() -> String {
            if let preferredLanguage = Locale.preferredLanguages.first {
                return string(for: preferredLanguage)
            }
            let locale = Locale.current
            var tag = locale.languageCode ?? "en"
            if !tag.contains("-") {
                // Append the region / script / variant designator, so
                // "de" can become "de-DE", "zh" can become "zh-Hant", etc.
                if let scriptCode = locale.scriptCode {
                    tag.append("-\(scriptCode)")
                }
                if let regionCode = locale.regionCode {
                    tag.append("-\(regionCode)")
                }
                if let variantCode = locale.variantCode {
                    tag.append("-\(variantCode)")
                }
            }
            return string(for: tag)
        }

        // Implements the language matching rules described at:
        // https://codeberg.org/eduVPN/documentation/src/branch/v3/server-discovery.md#language-matching
        // with once change: we also look for just the language code

        public func string(for languageTag: String) -> String {
            // languageTag should be a BCP47 tag
            switch self {
                case .stringForAnyLanguage(let string):
                    return string
                case .stringByLanguageTag(let map):
                    // Let's say the locale's language code is "de-DE".
                    // First, look for a key equal to "de-DE"
                    if let value = map[languageTag] {
                        return value
                    }

                    // Then, look for a key equal to "de"
                    // (this is not in the rules in server-discovery.md, but
                    // is used in eduvpn-common)
                    let dashIndex = languageTag.firstIndex(of: "-") ?? languageTag.endIndex
                    let languageCode = languageTag[languageTag.startIndex ..< dashIndex]
                    if !languageCode.isEmpty {
                        if let value = map[String(languageCode)] {
                            return value
                        }
                    }

                    // Then, look for a key that starts with "de-DE"
                    if let prefixMatch = map.keys.first(where: { $0.hasPrefix(languageTag) }) {
                        return map[prefixMatch]! // swiftlint:disable:this force_unwrapping
                    }

                    // Then, look for a key that starts with "de-"
                    if !languageCode.isEmpty {
                        if let prefixMatch = map.keys.first(where: { $0.hasPrefix("\(languageCode)-") }) {
                            return map[prefixMatch]! // swiftlint:disable:this force_unwrapping
                        } else if let languageCodeValue = map[String(languageCode)] {
                            return languageCodeValue
                        }
                    }

                    // Then, look for a key equal to "en-US"
                    if let value = map["en-US"] {
                        return value
                    }

                    // Then, look for a key that starts with "en"
                    if let prefixMatch = map.keys.first(where: { $0.hasPrefix("en") }) {
                        return map[prefixMatch]! // swiftlint:disable:this force_unwrapping
                    }

                    // If all that fails, return an arbitrary (but predictable) value from the map
                    if let lexicallyFirstKey = map.keys.sorted().first {
                        return map[lexicallyFirstKey]! // swiftlint:disable:this force_unwrapping
                    }

                    // If the map is empty, return a constant string
                    return "Unknown"
            }
        }

        public func matches(searchQuery: String) -> Bool {
            switch self {
                case .stringForAnyLanguage(let string):
                    return string.localizedCaseInsensitiveContains(searchQuery)
                case .stringByLanguageTag(let map):
                    return map.values.contains(where: {
                        $0.localizedCaseInsensitiveContains(searchQuery)
                    })
            }
        }
    }
}

extension EduVPNCommon {
    public struct Profile: Decodable, Sendable, Equatable {
        public let displayName: LanguageMappedString?
        public let isDefaultGateway: Bool
        public let priority: Int

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case isDefaultGateway = "default_gateway"
            case priority
        }
    }

    public struct Profiles: Decodable, Sendable {
        public let map: [String:Profile]?
        public let current: String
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
        public let displayName: LanguageMappedString?
        public let identifier: String
        public let profiles: Profiles

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case identifier
            case profiles
        }

        public init(displayName: LanguageMappedString?, identifier: String, profiles: Profiles) {
            self.displayName = displayName
            self.identifier = identifier
            self.profiles = profiles
        }
    }

    public struct InstituteAccessServerData: Decodable, Sendable {
        public let displayName: LanguageMappedString?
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
        public let displayName: LanguageMappedString?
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
        public let instituteAccessServers: [InstituteAccessServerData]?
        public let secureInternetServer: SecureInternetServerData?
        public let customServers: [SimpleServerData]?

        enum CodingKeys: String, CodingKey {
            case instituteAccessServers = "institute_access_servers"
            case secureInternetServer = "secure_internet_server"
            case customServers = "custom_servers"
        }

        public var isEmpty: Bool {
            (instituteAccessServers ?? []).isEmpty &&
            secureInternetServer == nil &&
            (customServers ?? []).isEmpty
        }
    }

    public enum Server: Decodable, Sendable, Identifiable, Hashable, Equatable {
        case instituteAccessServer(EduVPNCommon.InstituteAccessServerData)
        case secureInternetServer(EduVPNCommon.SecureInternetServerData)
        case customServer(EduVPNCommon.SimpleServerData)

        enum CodingKeys: String, CodingKey {
            case instituteAccessServer = "institute_access_server"
            case secureInternetServer = "secure_internet_server"
            case customServer = "custom_server"
            case serverType = "server_type"
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let serverTypeCode = try values.decode(UInt32.self, forKey: .serverType)
            let serverType = CEduVPNCommon.ServerType(rawValue: serverTypeCode)
            switch serverType {
                case ServerTypeInstituteAccess:
                    let instituteAccessServerData = try values.decode(EduVPNCommon.InstituteAccessServerData.self, forKey: .instituteAccessServer)
                    self = .instituteAccessServer(instituteAccessServerData)
                case ServerTypeSecureInternet:
                    let secureInternetServerData = try values.decode(EduVPNCommon.SecureInternetServerData.self, forKey: .secureInternetServer)
                    self = .secureInternetServer(secureInternetServerData)
                case ServerTypeCustom:
                    let customServerData = try values.decode(EduVPNCommon.SimpleServerData.self, forKey: .customServer)
                    self = .customServer(customServerData)
                default:
                    throw EduVPNCommonError.unknownServerType(serverTypeCode)
            }
        }

        public var serverId: String {
            switch self {
            case .instituteAccessServer(let serverData):
                serverData.identifier
            case .secureInternetServer(let serverData):
                serverData.identifier
            case .customServer(let serverData):
                serverData.identifier
            }
        }

        public var uniqueId: String {
            switch self {
                case .instituteAccessServer(let serverData):
                    "IA-\(serverData.identifier)"
                case .secureInternetServer(let serverData):
                    "SI-\(serverData.identifier)"
                case .customServer(let serverData):
                    "CS-\(serverData.identifier)"
            }
        }

        public static func rowId(_ serverType: EduVPNCommon.ServerType, _ serverId: String) -> String {
            "\(serverType.serverTypeId)-\(serverId)"
        }

        public var rowId: String {
            switch self {
            case .instituteAccessServer(let serverData):
                    Self.rowId(.instituteAccess, serverData.identifier)
            case .secureInternetServer(let serverData):
                    Self.rowId(.secureInternet, serverData.identifier)
            case .customServer(let serverData):
                    Self.rowId(.custom, serverData.identifier)
            }
        }

        public var serverType: CEduVPNCommon.ServerType {
            switch self {
                case .instituteAccessServer:
                    return ServerTypeInstituteAccess
                case .secureInternetServer:
                    return ServerTypeSecureInternet
                case .customServer:
                    return ServerTypeCustom
            }
        }

        public var id: String { serverId }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(serverId)
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.instituteAccessServer, .instituteAccessServer),
                (.secureInternetServer, .secureInternetServer),
                (.customServer, .customServer):
                return (lhs.serverId == rhs.serverId)
            default:
                return false
            }
        }
    }

    public struct DiscoveryServersAndOrganizations {
        public let servers: [DiscoveryServer]
        public let organizations: [DiscoveryOrganization]
    }

    public struct DiscoveryOrganizations: Decodable, Equatable {
        public let organizationList: [DiscoveryOrganization]?

        enum CodingKeys: String, CodingKey {
            case organizationList = "organization_list"
        }
    }

    public struct DiscoveryOrganization: Decodable, Identifiable, Equatable, Sendable {
        public let displayName: LanguageMappedString?
        public let orgId: String

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case orgId = "org_id"
        }

        public var id: String { "disco-org-\(orgId)" }
    }

    public struct DiscoveryServers: Decodable, Equatable {
        public let serverList: [DiscoveryServer]?

        enum CodingKeys: String, CodingKey {
            case serverList = "server_list"
        }
    }

    public enum DiscoveryServerType: String, Decodable, Sendable {
        case instituteAccess = "institute_access"
        case secureInternet = "secure_internet"
    }

    public struct DiscoveryServer: Decodable, Identifiable, Equatable, Sendable {
        public let baseURL: String
        public let displayName: LanguageMappedString?
        public let serverType: DiscoveryServerType
        public let countryCode: String?

        enum CodingKeys: String, CodingKey {
            case baseURL = "base_url"
            case displayName = "display_name"
            case serverType = "server_type"
            case countryCode = "country_code"
        }

        public var id: String { "disco-server-\(baseURL)" }
    }
}

func logMessageForJSONTokens(_ jsonString: String) -> String {
    var message = ""
    var eos = jsonString.endIndex
    var position = jsonString.startIndex

    repeat {
        var searchRange = Range(uncheckedBounds: (lower: position, upper: eos))
        if let matchingRange = jsonString.range(of: "_token", range: searchRange) {
            let start = jsonString.index(matchingRange.lowerBound, offsetBy: -20, limitedBy: position) ?? position
            let end = jsonString.index(matchingRange.upperBound, offsetBy: 10, limitedBy: eos) ?? eos
            if (start > position) {
                message.append(" ... ")
            }
            let range = Range(uncheckedBounds: (lower: start, upper: end))
            message.append(jsonString.substring(with: range))
            position = end
        } else {
            break
        }
    } while (position < eos)

    let start = jsonString.index(eos, offsetBy: -40, limitedBy: position) ?? position
    let end =  eos
    if (start > position) {
        message.append(" ... ")
        let range = Range(uncheckedBounds: (lower: start, upper: end))
        message.append(jsonString.substring(with: range))
    }

    return message
}
