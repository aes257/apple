//
//  Crypto.swift
//  EduVPN
//
//  Copyright © 2021-2025 The Commons Conservancy. All rights reserved.
//

import Foundation
import os.log

enum CryptoError: Error {
    case keyCreationFailed
}

internal class Crypto {
    nonisolated(unsafe) static let shared = Crypto()

    private let keyName = "disk_storage_key"

    private let hasSecurityEnclave: Bool
    private let algorithm: SecKeyAlgorithm
    private let keySize: Int
    private let keyType: CFString

    init() {
        var attributes = [String: Any]()
        attributes[kSecAttrKeyType as String] = kSecAttrKeyTypeEC
        attributes[kSecAttrKeySizeInBits as String] = 256
        #if !targetEnvironment(simulator)
        attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
        #endif

        var error: Unmanaged<CFError>?
        let randomKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error)

        if randomKey != nil {
            self.hasSecurityEnclave = true
            self.keySize = 256
            self.keyType = kSecAttrKeyTypeEC
            self.algorithm = .eciesEncryptionCofactorVariableIVX963SHA256AESGCM
        } else {
            self.hasSecurityEnclave = false
            self.keySize = 4096
            self.keyType = kSecAttrKeyTypeRSA
            self.algorithm = .rsaEncryptionOAEPSHA512AESGCM
        }

        let hasSecurityEnclave = self.hasSecurityEnclave
        Task {
            await MainActor.run {
                if hasSecurityEnclave {
                    EduVPNCommon.logCallback?("Crypto.init: Security enclave is available")
                } else {
                    EduVPNCommon.logCallback?("Crypto.init: Security enclave is not available")
                }
            }
        }
    }

    private func makeAndStoreKey(name: String) throws -> SecKey {
        Task {
            await MainActor.run {
                EduVPNCommon.logCallback?("Crypto: makeAndStoreKey")
            }
        }
        guard let access =
            SecAccessControlCreateWithFlags(
                kCFAllocatorDefault,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                self.hasSecurityEnclave ? SecAccessControlCreateFlags.privateKeyUsage : [],
                nil) else {
                    throw CryptoError.keyCreationFailed
        }
        var attributes = [String: Any]()
        attributes[kSecAttrKeyType as String] = self.keyType
        attributes[kSecAttrKeySizeInBits as String] = self.keySize
        #if targetEnvironment(simulator)
        print("SIMULATOR does not support secure enclave.")
        #else
        if self.hasSecurityEnclave {
            attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
        }
        #endif

        let tag = name
        attributes[kSecPrivateKeyAttrs as String] = [
            kSecAttrIsPermanent as String: true,
            kSecAttrApplicationTag as String: tag,
            kSecAttrAccessControl as String: access
        ]

        var error: Unmanaged<CFError>?
        let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error)

        if let error = error {
            let err = error.takeRetainedValue() as Error
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: makeAndStoreKey: Error: \(err.localizedDescription)")
                }
            }
            throw err
        }

        guard let unwrappedPrivateKey = privateKey else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: makeAndStoreKey: Error: private key is nil")
                }
            }
            throw CryptoError.keyCreationFailed
        }

        return unwrappedPrivateKey
    }

    private func loadKey(name: String) -> SecKey? {
        Task {
            await MainActor.run {
                EduVPNCommon.logCallback?("Crypto: loadKey")
            }
        }
        let tag = name
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag,
            kSecAttrKeyType as String: self.keyType,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: loadKey: SecItemCopyMatching failed (return status: \(status))")
                }
            }
            return nil
        }
        return (item as! SecKey) // swiftlint:disable:this force_cast
    }

    func encrypt(data clearTextData: Data) throws -> Data? {
        let key = try loadKey(name: keyName) ?? makeAndStoreKey(name: keyName)

        guard let publicKey = SecKeyCopyPublicKey(key) else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: encrypt: Can't get public key")
                }
            }
            return nil
        }
        let algorithm: SecKeyAlgorithm = self.algorithm
        guard SecKeyIsAlgorithmSupported(publicKey, .encrypt, algorithm) else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: encrypt: Algorithm not supported")
                }
            }
            return nil
        }
        var error: Unmanaged<CFError>?
        let cipherTextData = SecKeyCreateEncryptedData(publicKey, algorithm,
                                                       clearTextData as CFData,
                                                       &error) as Data?
        if let error = error {
            let err = error.takeRetainedValue() as Error
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: encrypt: Error: \(err.localizedDescription)")
                }
            }
            return nil
        }
        guard cipherTextData != nil else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: encrypt: cipherTextData is nil")
                }
            }
            return nil
        }

        os_log("Encrypted data.", log: .default, type: .info)
        return cipherTextData
    }

    func decrypt(data cipherTextData: Data) -> Data? {
        guard let key = loadKey(name: keyName) else { return nil }

        let algorithm: SecKeyAlgorithm = self.algorithm
        guard SecKeyIsAlgorithmSupported(key, .decrypt, algorithm) else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: decrypt: Algorithm not supported")
                }
            }
            return nil
        }

        var error: Unmanaged<CFError>?
        let clearTextData = SecKeyCreateDecryptedData(key,
                                                      algorithm,
                                                      cipherTextData as CFData,
                                                      &error) as Data?
        if let error = error {
            let err = error.takeRetainedValue() as Error
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: decrypt: Error: \(err.localizedDescription)")
                }
            }
            return nil
        }
        guard clearTextData != nil else {
            Task {
                await MainActor.run {
                    EduVPNCommon.logCallback?("Crypto: decrypt: clearTextData is nil")
                }
            }
            return nil
        }
        os_log("Decrypted data.", log: .default, type: .info)
        return clearTextData
    }
}
