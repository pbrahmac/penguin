import CommonCrypto
import CryptoKit
import Foundation
import SQLite3
import Security

public enum ChromiumCookieError: Error, Sendable, Equatable {
    case databaseMissing
    case openFailed(String)
    case queryFailed(String)
    case unsupportedDatabaseVersion(Int)
    case keychainDenied
    case keychainItemMissing
    case decryptionFailed
    case noCookiesForSite

    public var message: String {
        switch self {
        case .databaseMissing:
            return "The browser’s cookie database wasn’t found. Open the site in a Chromium tab in Yab, then try again."
        case .openFailed(let detail):
            return "The cookie database couldn’t be opened. \(detail)"
        case .queryFailed(let detail):
            return "The cookie database couldn’t be read. \(detail)"
        case .unsupportedDatabaseVersion(let version):
            return "This browser’s cookie database version (\(version)) isn’t supported yet."
        case .keychainDenied:
            return "macOS didn’t allow access to the browser’s cookie key. Unlock the keychain or choose “Always Allow”, then try again."
        case .keychainItemMissing:
            return "The browser’s “Safe Storage” key wasn’t found in the keychain. Open the browser and try again."
        case .decryptionFailed:
            return "Cookies were found but couldn’t be decrypted. The browser may have changed its storage format."
        case .noCookiesForSite:
            return "No cookies were found for this site."
        }
    }
}

/// Reads a Chromium-family SQLite cookie database and decrypts `v10`/`v11`
/// values using the macOS Safe Storage key. The database is copied to a private
/// temp directory first, so a running browser is never contended with and its
/// data is never modified.
public struct ChromiumCookieReader: Sendable {
    public var keychainService: String
    /// Optional key override for tests; production passes nil.
    public var keyOverride: Data?

    public init(keychainService: String = "Yab Safe Storage", keyOverride: Data? = nil) {
        self.keychainService = keychainService
        self.keyOverride = keyOverride
    }

    public func cookies(databaseURL: URL, for host: String, fileManager: FileManager = .default) throws -> NetscapeCookieJar {
        guard fileManager.fileExists(atPath: databaseURL.path) else {
            throw ChromiumCookieError.databaseMissing
        }
        let key: Data
        if let keyOverride {
            key = keyOverride
        } else {
            key = try Self.safeStorageKey(service: keychainService)
        }

        let work = fileManager.temporaryDirectory.appendingPathComponent("penguin-cookies-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: work.path)
        defer { try? fileManager.removeItem(at: work) }

        let copied = work.appendingPathComponent("Cookies")
        do {
            try fileManager.copyItem(at: databaseURL, to: copied)
            for suffix in ["-wal", "-shm", "-journal"] {
                let sibling = URL(fileURLWithPath: databaseURL.path + suffix)
                if fileManager.fileExists(atPath: sibling.path) {
                    try? fileManager.copyItem(at: sibling, to: URL(fileURLWithPath: copied.path + suffix))
                }
            }
        } catch {
            throw ChromiumCookieError.openFailed("The database copy failed.")
        }
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copied.path)

        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(copied.path, &database, flags, nil) == SQLITE_OK, let database else {
            throw ChromiumCookieError.openFailed("SQLite could not open the copy.")
        }
        defer { sqlite3_close(database) }

        let version = try metaVersion(database)
        guard version <= 24 else {
            throw ChromiumCookieError.unsupportedDatabaseVersion(version)
        }

        let sql = """
        SELECT host_key, name, value, encrypted_value, path, expires_utc,
               is_secure, is_httponly, is_persistent, has_expires
        FROM cookies
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ChromiumCookieError.queryFailed("The cookies table could not be queried.")
        }
        defer { sqlite3_finalize(statement) }

        let targetHost = host.lowercased()
        var cookies: [NetscapeCookie] = []
        var sawEncryptedFailure = false
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let hostKey = stringColumn(statement, 0), let name = stringColumn(statement, 1) else { continue }
            guard Self.domainApplies(hostKey, to: targetHost) else { continue }

            let encrypted = blobColumn(statement, 3)
            let plainValue = stringColumn(statement, 2) ?? ""
            let value: String?
            if let encrypted, !encrypted.isEmpty {
                do {
                    value = try decryptChromiumValue(encrypted, hostKey: hostKey, key: key)
                } catch {
                    sawEncryptedFailure = true
                    continue
                }
            } else {
                value = plainValue
            }
            guard let value, !value.isEmpty else { continue }

            let path = stringColumn(statement, 4) ?? "/"
            let expiresMicros = int64Column(statement, 5) ?? 0
            let isSecure = (int64Column(statement, 6) ?? 0) != 0
            let isHTTPOnly = (int64Column(statement, 7) ?? 0) != 0
            let hasExpires = (int64Column(statement, 9) ?? 0) != 0
            let expires: Date? = (hasExpires && expiresMicros > 0)
                ? Date(timeIntervalSince1970: TimeInterval(expiresMicros) / 1_000_000 - 11_644_473_600)
                : nil
            if let expires, expires < Date() { continue }

            cookies.append(NetscapeCookie(
                domain: hostKey,
                includeSubdomains: hostKey.hasPrefix("."),
                path: path,
                isSecure: isSecure,
                expires: expires,
                name: name,
                value: value,
                isHTTPOnly: isHTTPOnly
            ))
        }

        if cookies.isEmpty {
            if sawEncryptedFailure { throw ChromiumCookieError.decryptionFailed }
            throw ChromiumCookieError.noCookiesForSite
        }
        return NetscapeCookieJar(cookies: cookies)
    }

    // MARK: - Diagnostic

    /// Reads the keychain key and decrypts a sample of the database, without
    /// exporting any cookie. Used by the Settings "Check Access" button so a
    /// permission prompt happens there instead of mid-download.
    public func validateAccess(databaseURL: URL, sampleLimit: Int = 25) throws -> Int {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw ChromiumCookieError.databaseMissing
        }
        let key: Data
        if let keyOverride {
            key = keyOverride
        } else {
            key = try Self.safeStorageKey(service: keychainService)
        }

        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("penguin-cookies-check-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: work.path)
        defer { try? FileManager.default.removeItem(at: work) }

        let copied = work.appendingPathComponent("Cookies")
        do {
            try FileManager.default.copyItem(at: databaseURL, to: copied)
            for suffix in ["-wal", "-shm"] {
                let sibling = URL(fileURLWithPath: databaseURL.path + suffix)
                if FileManager.default.fileExists(atPath: sibling.path) {
                    try? FileManager.default.copyItem(at: sibling, to: URL(fileURLWithPath: copied.path + suffix))
                }
            }
        } catch {
            throw ChromiumCookieError.openFailed("The database copy failed.")
        }

        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(copied.path, &database, flags, nil) == SQLITE_OK, let database else {
            throw ChromiumCookieError.openFailed("SQLite could not open the copy.")
        }
        defer { sqlite3_close(database) }

        var statement: OpaquePointer?
        let sql = "SELECT host_key, encrypted_value FROM cookies WHERE length(encrypted_value) > 3 LIMIT \(max(1, sampleLimit))"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ChromiumCookieError.queryFailed("The cookies table could not be queried.")
        }
        defer { sqlite3_finalize(statement) }

        var decrypted = 0
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let hostKey = stringColumn(statement, 0), let encrypted = blobColumn(statement, 1) else { continue }
            if (try? decryptChromiumValue(encrypted, hostKey: hostKey, key: key)) != nil {
                decrypted += 1
            }
        }
        guard decrypted > 0 else { throw ChromiumCookieError.decryptionFailed }
        return decrypted
    }

    // MARK: - Database

    private func metaVersion(_ database: OpaquePointer) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT value FROM meta WHERE key = 'version'", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            // Some builds omit meta; assume a layout we can inspect per value.
            return 0
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        if let text = sqlite3_column_text(statement, 0) {
            return Int(String(cString: text)) ?? 0
        }
        return 0
    }

    private func stringColumn(_ statement: OpaquePointer, _ index: Int32) -> String? {
        guard let text = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: text)
    }

    private func blobColumn(_ statement: OpaquePointer, _ index: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(statement, index) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, index))
        guard count > 0 else { return nil }
        return Data(bytes: bytes, count: count)
    }

    private func int64Column(_ statement: OpaquePointer, _ index: Int32) -> Int64? {
        guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(statement, index)
    }

    static func domainApplies(_ cookieDomain: String, to host: String) -> Bool {
        let domain = cookieDomain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let target = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return target == domain || target.hasSuffix("." + domain)
    }

    // MARK: - Decryption

    public static func safeStorageKey(service: String) throws -> Data {
        if let cached = SafeStorageKeyCache.shared.key(for: service) {
            return cached
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let password = String(data: data, encoding: .utf8) else {
                throw ChromiumCookieError.keychainItemMissing
            }
            let key = deriveKey(password: password)
            // macOS treats every keychain read as a separate access request for
            // an app that is not in the item's ACL. Cache the derived key for
            // this process so a queue of downloads asks at most once.
            SafeStorageKeyCache.shared.store(key, for: service)
            return key
        case errSecItemNotFound:
            throw ChromiumCookieError.keychainItemMissing
        default:
            throw ChromiumCookieError.keychainDenied
        }
    }

    /// Chromium on macOS: PBKDF2-HMAC-SHA1(password, "saltysalt", 1003, 16).
    public static func deriveKey(password: String) -> Data {
        pbkdf2SHA1(password: Data(password.utf8), salt: Data("saltysalt".utf8), iterations: 1003, keyLength: 16)
    }

    static func pbkdf2SHA1(password: Data, salt: Data, iterations: Int, keyLength: Int) -> Data {
        let key = SymmetricKey(data: password)
        var derived = Data()
        var block: UInt32 = 1
        while derived.count < keyLength {
            var saltBlock = salt
            saltBlock.append(contentsOf: withUnsafeBytes(of: block.bigEndian) { Array($0) })
            var u = Data(HMAC<Insecure.SHA1>.authenticationCode(for: saltBlock, using: key))
            var t = u
            if iterations > 1 {
                for _ in 1..<iterations {
                    u = Data(HMAC<Insecure.SHA1>.authenticationCode(for: u, using: key))
                    for index in 0..<t.count { t[index] ^= u[index] }
                }
            }
            derived.append(t)
            block += 1
        }
        return derived.prefix(keyLength)
    }

    func decryptChromiumValue(_ encrypted: Data, hostKey: String, key: Data) throws -> String {
        guard encrypted.count > 3 else { throw ChromiumCookieError.decryptionFailed }
        let prefix = String(decoding: encrypted.prefix(3), as: UTF8.self)
        guard prefix == "v10" || prefix == "v11" else {
            // v20 (app-bound) and unknown schemes are not supported.
            throw ChromiumCookieError.decryptionFailed
        }
        let ciphertext = encrypted.dropFirst(3)
        guard let plaintext = Self.aesCBCDecrypt(Data(ciphertext), key: key) else {
            throw ChromiumCookieError.decryptionFailed
        }
        // Chromium 130+ prepends a 32-byte SHA-256 of the host key.
        var value = plaintext
        if value.count >= 32 {
            let hostHash = Data(SHA256.hash(data: Data(hostKey.utf8)))
            if value.prefix(32) == hostHash {
                value = value.dropFirst(32)
            }
        }
        guard let string = String(data: value, encoding: .utf8) else {
            throw ChromiumCookieError.decryptionFailed
        }
        return string
    }

    static func aesCBCDecrypt(_ data: Data, key: Data) -> Data? {
        let iv = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status = key.withUnsafeBytes { keyBytes in
            iv.withUnsafeBytes { ivBytes in
                data.withUnsafeBytes { dataBytes in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress, key.count,
                        ivBytes.baseAddress,
                        dataBytes.baseAddress, data.count,
                        &output, output.count,
                        &outputLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(output.prefix(outputLength))
    }

    static func aesCBCEncrypt(_ data: Data, key: Data) -> Data? {
        let iv = [UInt8](repeating: 0x20, count: kCCBlockSizeAES128)
        var output = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status = key.withUnsafeBytes { keyBytes in
            iv.withUnsafeBytes { ivBytes in
                data.withUnsafeBytes { dataBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress, key.count,
                        ivBytes.baseAddress,
                        dataBytes.baseAddress, data.count,
                        &output, output.count,
                        &outputLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return Data(output.prefix(outputLength))
    }

    /// Test helper: produce a `v10` value in either plaintext layout.
    public static func encryptedFixtureValue(_ plaintext: String, key: Data, hostKey: String, includeHostHash: Bool) -> Data {
        var payload = Data()
        if includeHostHash {
            payload.append(Data(SHA256.hash(data: Data(hostKey.utf8))))
        }
        payload.append(Data(plaintext.utf8))
        let ciphertext = aesCBCEncrypt(payload, key: key) ?? Data()
        return Data("v10".utf8) + ciphertext
    }
}

/// Process-lifetime cache for derived Safe Storage keys. The key is never
/// written to disk; it only avoids repeated keychain prompts while Penguin is
/// running.
private final class SafeStorageKeyCache: @unchecked Sendable {
    static let shared = SafeStorageKeyCache()

    private let lock = NSLock()
    private var keys: [String: Data] = [:]

    func key(for service: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return keys[service]
    }

    func store(_ key: Data, for service: String) {
        lock.lock()
        defer { lock.unlock() }
        keys[service] = key
    }
}
