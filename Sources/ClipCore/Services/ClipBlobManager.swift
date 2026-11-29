import Foundation
import CryptoKit

/// Externalized Media Sandbox managing large image and payload blobs outside of SQLite
public final class ClipBlobManager: @unchecked Sendable {
    public static let shared = ClipBlobManager()

    public static let blobThresholdBytes: Int = 100 * 1024 // 100 KB threshold

    public let blobsDirectoryURL: URL
    private let fileManager = FileManager.default

    public init(customDirectoryURL: URL? = nil) {
        if let custom = customDirectoryURL {
            self.blobsDirectoryURL = custom
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let legacy = appSupport.appendingPathComponent("NotchKit/Blobs", isDirectory: true)
            let flux = appSupport.appendingPathComponent("FluxBar/Blobs", isDirectory: true)
            self.blobsDirectoryURL = fileManager.fileExists(atPath: legacy.path) ? legacy : flux
        }
        createDirectoryIfNeeded()
    }

    private func createDirectoryIfNeeded() {
        if !fileManager.fileExists(atPath: blobsDirectoryURL.path) {
            try? fileManager.createDirectory(at: blobsDirectoryURL, withIntermediateDirectories: true, attributes: [
                .posixPermissions: 0o700 // Restricted to owner only
            ])
        }
    }

    /// Computes SHA-256 content address for arbitrary binary data
    public static func computeHash(data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Stores a payload if it exceeds threshold, returning `blob://<hash>` reference, or nil if <= threshold
    public func storeBlobIfExceedsThreshold(data: Data) throws -> String? {
        guard data.count > Self.blobThresholdBytes else {
            return nil
        }
        return try storeBlob(data: data)
    }

    /// Stores data with SHA-256 content addressing and AES-GCM encryption, returning `blob://<hash>` reference
    public func storeBlob(data: Data) throws -> String {
        createDirectoryIfNeeded()
        let hash = Self.computeHash(data: data)
        let fileURL = blobsDirectoryURL.appendingPathComponent("\(hash).bin")

        if !fileManager.fileExists(atPath: fileURL.path) {
            let encrypted = try ClipEncryptionManager.shared.encrypt(data: data)
            let payloadToStore = Data("FBC1".utf8) + encrypted
            try payloadToStore.write(to: fileURL, options: .atomic)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }

        return "blob://\(hash)"
    }

    /// Retrieves data from `blob://<hash>` reference or raw hash, decrypting AES-GCM payload
    public func retrieveBlob(reference: String) -> Data? {
        let hash: String
        if reference.hasPrefix("blob://") {
            hash = String(reference.dropFirst(7))
        } else {
            hash = reference
        }

        let fileURL = blobsDirectoryURL.appendingPathComponent("\(hash).bin")
        guard let rawData = try? Data(contentsOf: fileURL) else {
            return nil
        }
        if rawData.starts(with: Data("FBC1".utf8)) {
            return try? ClipEncryptionManager.shared.decrypt(data: rawData.dropFirst(4))
        }
        // Existing releases stored either raw or unframed encrypted payloads.
        if let data = try? ClipEncryptionManager.shared.decrypt(data: rawData) { return data }
        let knownRaw = rawData.starts(with: [0x89, 0x50, 0x4e, 0x47]) || rawData.starts(with: [0x49, 0x49, 0x2a, 0x00]) || rawData.starts(with: [0x4d, 0x4d, 0x00, 0x2a]) || rawData.starts(with: Data("{\\rtf".utf8))
        return knownRaw ? rawData : nil
    }

    /// Deletes a blob given its reference
    public func deleteBlob(reference: String) {
        let hash = reference.hasPrefix("blob://") ? String(reference.dropFirst(7)) : reference
        let fileURL = blobsDirectoryURL.appendingPathComponent("\(hash).bin")
        try? fileManager.removeItem(at: fileURL)
    }

    /// Total size in bytes of all externalized blobs
    public var totalBlobsSizeBytes: Int64 {
        guard let files = try? fileManager.contentsOfDirectory(at: blobsDirectoryURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for file in files {
            if let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
