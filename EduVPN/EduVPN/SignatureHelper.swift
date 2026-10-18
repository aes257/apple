//
//  SignatureHelper.swift
//  EduVPN
//
//  SignatureHelper: Helper to verify minisign signatures.
//

import Foundation
import BLAKE2
import CryptoKit

enum SignatureHelperError: LocalizedError {
    case signatureFetchFailed
    case invalidPublicKey
    case invalidSignature
    case publicKeyIdMismatch
    case unsupportedAlgorithm
    case legacySignatureNotAllowed
    case legacySignatureNotAllowedForFileVerification
    case hashingFailure(String)
    case signatureVerificationFailure

    var localizedDescription: String? {
        switch self {
        case .signatureFetchFailed:
            return NSLocalizedString(
                "Fetching signature failed.",
                comment: "error message")
        case .invalidPublicKey:
            return NSLocalizedString(
                "Invalid public key",
                comment: "error message")
        case .invalidSignature:
            return NSLocalizedString(
                "Invalid signature",
                comment: "error message")
        case .publicKeyIdMismatch:
            return NSLocalizedString(
                "Public key id mismatch",
                comment: "error message")
        case .unsupportedAlgorithm:
            return NSLocalizedString(
                "Unsupported algorithm.",
                comment: "error message")
        case .legacySignatureNotAllowed:
            return NSLocalizedString(
                "Legacy minisign signature is not allowed",
                comment: "error message")
        case .legacySignatureNotAllowedForFileVerification:
            return NSLocalizedString(
                "Legacy minisign signature is not allowed for verifying files",
                comment: "error message")
        case .hashingFailure(let errorDescription):
                return NSLocalizedString("Hashing failure: \(errorDescription)", comment: "error message")
        case .signatureVerificationFailure:
            return NSLocalizedString("Signature verification failure.", comment: "error message")
        }
    }
}

struct SignatureHelper {

    static var isLegacySignatureAllowed = true

    static func minisignSignatureFromFile(data: Data) throws -> Data {
        if let signatureFileContent = String(data: data, encoding: .utf8) {
            let lines = signatureFileContent.split(separator: "\n")
            if lines.indices.contains(1) {
                let signatureString = lines[1]
                if let signatureData = signatureString.data(using: .utf8), let signatureDataDecoded = Data(base64Encoded: signatureData) {
                    return signatureDataDecoded
                }
            }
        }
        throw SignatureHelperError.signatureFetchFailed
    }

    static func verify(signatureWithMetadata: Data, data: Data, publicKeyWithMetadata: Data) throws {
        guard publicKeyWithMetadata.count == 42 else {
            throw SignatureHelperError.invalidPublicKey
        }

        guard signatureWithMetadata.count == 74 else {
            throw SignatureHelperError.invalidSignature
        }

        guard publicKeyWithMetadata.subdata(in: 2..<10) == signatureWithMetadata.subdata(in: 2..<10) else {
            throw SignatureHelperError.publicKeyIdMismatch
        }

        let signatureAlgorithmId = String(data: signatureWithMetadata.subdata(in: 0..<2), encoding: .utf8)
        guard signatureAlgorithmId == "Ed" || signatureAlgorithmId == "ED" else {
            throw SignatureHelperError.unsupportedAlgorithm
        }

        let isPreHashed: Bool = (signatureAlgorithmId == "ED")

        guard isLegacySignatureAllowed || isPreHashed else {
            throw SignatureHelperError.legacySignatureNotAllowed
        }

        let publicKey = publicKeyWithMetadata.subdata(in: 10..<42)
        let signature = signatureWithMetadata.subdata(in: 10..<74)

        if isPreHashed {
            do {
                var hasher = try BLAKE2b()
                hasher.update(data: data)
                let digest: Data = hasher.finalize()
                let isVerified: Bool = self.verify(message: digest,
                                                   publicKey: Array(publicKey),
                                                   signature: Array(signature))
                guard isVerified else {
                    throw SignatureHelperError.signatureVerificationFailure
                }
            } catch {
                throw SignatureHelperError.hashingFailure(error.localizedDescription)
            }
        } else {
            let isVerified: Bool = self.verify(message: data,
                                               publicKey: Array(publicKey),
                                               signature: Array(signature))
            guard isVerified else {
                throw SignatureHelperError.signatureVerificationFailure
            }
        }
    }

    static func verifyTask(signatureWithMetadata: Data, localFileURL: URL, publicKeyWithMetadata: Data,
                           readByteCountCallback: @escaping (Int) -> Void) throws -> Task<Bool, any Error> {
        guard publicKeyWithMetadata.count == 42 else {
            throw SignatureHelperError.invalidPublicKey
        }

        guard signatureWithMetadata.count == 74 else {
            throw SignatureHelperError.invalidSignature
        }

        guard publicKeyWithMetadata.subdata(in: 2..<10) == signatureWithMetadata.subdata(in: 2..<10) else {
            throw SignatureHelperError.publicKeyIdMismatch
        }

        let signatureAlgorithmId = String(data: signatureWithMetadata.subdata(in: 0..<2), encoding: .utf8)
        guard signatureAlgorithmId == "Ed" || signatureAlgorithmId == "ED" else {
            throw SignatureHelperError.unsupportedAlgorithm
        }

        let isPreHashed: Bool = (signatureAlgorithmId == "ED")

        guard isPreHashed else {
            throw SignatureHelperError.legacySignatureNotAllowedForFileVerification
        }

        let publicKey = publicKeyWithMetadata.subdata(in: 10..<42)
        let signature = signatureWithMetadata.subdata(in: 10..<74)

        return Task.detached(priority: .background) {
            let message: Data? = try {
                let fileHandle = try FileHandle(forReadingFrom: localFileURL)
                defer {
                    do {
                        try fileHandle.close()
                    } catch {
                        // Nothing to do
                    }
                }
                do {
                    var hasher = try BLAKE2b()
                    var readByteCount = 0
                    while let data = try fileHandle.read(upToCount: 4096) {
                        try Task.checkCancellation()
                        hasher.update(data: data)
                        readByteCount += data.count
                        Task { [readByteCount] in
                            await MainActor.run {
                                readByteCountCallback(readByteCount)
                            }
                        }
                    }
                    try Task.checkCancellation()
                    let digest: Data = hasher.finalize()
                    return digest
                } catch {
                    return nil
                }
            }()

            if let message = message {
                try Task.checkCancellation()
                let isVerified: Bool = self.verify(message: message,
                                                   publicKey: Array(publicKey),
                                                   signature: Array(signature))
                return isVerified
            } else {
                return false
            }
        }
    }

    private typealias Bytes = [UInt8]

    private static func verify(message: Data, publicKey: Bytes, signature: Bytes) -> Bool {
        guard publicKey.count == 32 else {
            return false
        }

        do {
            let cryptoKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
            return cryptoKey.isValidSignature(signature, for: message)
        } catch {
            return false
        }

    }
}
