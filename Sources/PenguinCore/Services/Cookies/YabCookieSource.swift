import Foundation

public struct YabSpace: Identifiable, Sendable, Equatable {
    public let id: String
    public var logicalID: String?
    public var name: String
    public var databaseURL: URL?
    public var isShared: Bool

    public init(id: String, logicalID: String? = nil, name: String, databaseURL: URL?, isShared: Bool) {
        self.id = id
        self.logicalID = logicalID
        self.name = name
        self.databaseURL = databaseURL
        self.isShared = isShared
    }
}

public enum YabCookieError: Error, Sendable, Equatable {
    case notInstalled
    case noSpaces
    case multipleSpaces
    case spaceNotFound
    case privateSpace
    case databaseMissing
    case keychainDenied
    case decryptionFailed
    case noCookiesForSite
    case unsupported(String)

    public var message: String {
        switch self {
        case .notInstalled:
            return "Yab isn’t installed, or its data folder wasn’t found."
        case .noSpaces:
            return "Yab has no Chromium spaces with on-disk cookies yet. Open a site in a Chromium tab in Yab."
        case .multipleSpaces:
            return "Choose which Yab space to read cookies from in Settings."
        case .spaceNotFound:
            return "That Yab space wasn’t found. Choose another space in Settings."
        case .privateSpace:
            return "Private Yab spaces don’t keep cookies on disk. Use a normal space."
        case .databaseMissing:
            return "Yab has no cookie database for that space yet. Open the site in a Chromium tab in Yab and sign in."
        case .keychainDenied:
            return "macOS didn’t allow access to Yab’s cookie key. Unlock the keychain or choose “Always Allow”, then try again."
        case .decryptionFailed:
            return "Yab’s cookies were found but couldn’t be decrypted. Quit and reopen Yab, then try again."
        case .noCookiesForSite:
            return "No cookies were found for this site in Yab’s Chromium tabs. If you signed in in a WebKit tab, open the site in a Chromium tab and sign in there."
        case .unsupported(let detail):
            return detail
        }
    }
}

public struct YabCookieSource: Sendable {
    public var root: URL
    public var keychainService: String

    public init(
        root: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Yab", isDirectory: true),
        keychainService: String = "Yab Safe Storage"
    ) {
        self.root = root
        self.keychainService = keychainService
    }

    public var isInstalled: Bool {
        FileManager.default.fileExists(atPath: root.path)
    }

    public func spaces() throws -> [YabSpace] {
        guard isInstalled else { throw YabCookieError.notInstalled }
        let chromium = root.appendingPathComponent("Chromium", isDirectory: true)
        let contents = (try? FileManager.default.contentsOfDirectory(at: chromium, includingPropertiesForKeys: nil)) ?? []
        let spaceDirectories = contents.filter {
            $0.hasDirectoryPath && $0.lastPathComponent.hasPrefix("space-")
        }
        guard !spaceDirectories.isEmpty else { throw YabCookieError.noSpaces }

        let profiles = loadProfiles()
        let names = loadSpaceNames()
        var result: [YabSpace] = []
        for directory in spaceDirectories {
            let physical = String(directory.lastPathComponent.dropFirst("space-".count))
            let profile = profiles[physical]
            let logical = profile?.logical
            let name = logical.flatMap { names[$0] } ?? names[physical] ?? (spaceDirectories.count == 1 ? "Default space" : "Space \(physical.prefix(8))")
            let database = directory.appendingPathComponent("Cookies")
            result.append(YabSpace(
                id: physical,
                logicalID: logical,
                name: name,
                databaseURL: FileManager.default.fileExists(atPath: database.path) ? database : nil,
                isShared: profile?.shared ?? false
            ))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func jar(for url: URL, spaceID: String? = nil) throws -> NetscapeCookieJar {
        guard let host = url.host?.lowercased() else {
            throw YabCookieError.noCookiesForSite
        }
        let selected = try selectedSpace(spaceID: spaceID)
        guard let database = selected.databaseURL else {
            throw YabCookieError.databaseMissing
        }
        let reader = ChromiumCookieReader(keychainService: keychainService)
        do {
            let jar = try reader.cookies(databaseURL: database, for: host)
            return jar.filtered(forHost: host)
        } catch ChromiumCookieError.keychainDenied, ChromiumCookieError.keychainItemMissing {
            throw YabCookieError.keychainDenied
        } catch ChromiumCookieError.noCookiesForSite {
            throw YabCookieError.noCookiesForSite
        } catch ChromiumCookieError.databaseMissing {
            throw YabCookieError.databaseMissing
        } catch ChromiumCookieError.decryptionFailed {
            throw YabCookieError.decryptionFailed
        } catch {
            throw YabCookieError.unsupported("Yab’s cookie data couldn’t be read. It may use an unsupported format.")
        }
    }

    /// Opens the selected space's database and checks that the keychain key can
    /// actually decrypt a sample. This is what the Settings "Check Access"
    /// button calls so the permission prompt happens before a download.
    public func validateAccess(spaceID: String? = nil) throws -> (space: YabSpace, cookiesChecked: Int) {
        let selected = try selectedSpace(spaceID: spaceID)
        guard let database = selected.databaseURL else {
            throw YabCookieError.databaseMissing
        }
        let reader = ChromiumCookieReader(keychainService: keychainService)
        do {
            let count = try reader.validateAccess(databaseURL: database)
            return (selected, count)
        } catch ChromiumCookieError.keychainDenied, ChromiumCookieError.keychainItemMissing {
            throw YabCookieError.keychainDenied
        } catch ChromiumCookieError.decryptionFailed {
            throw YabCookieError.decryptionFailed
        } catch ChromiumCookieError.databaseMissing {
            throw YabCookieError.databaseMissing
        } catch {
            throw YabCookieError.unsupported("Yab’s cookie database couldn’t be read. It may be in an unsupported format.")
        }
    }

    private func selectedSpace(spaceID: String?) throws -> YabSpace {
        let spaces = try spaces()
        if let spaceID {
            guard let match = spaces.first(where: { $0.id == spaceID || $0.logicalID == spaceID }) else {
                throw YabCookieError.spaceNotFound
            }
            return match
        }
        // No explicit space: use the one whose cookie database was written most
        // recently. Yab updates it as tabs are used, which matches the
        // "Most recent" choice in Settings.
        let candidates = spaces.filter { $0.databaseURL != nil }
        guard let newest = candidates.max(by: { lhs, rhs in
            modified(lhs.databaseURL) < modified(rhs.databaseURL)
        }) else {
            throw YabCookieError.noSpaces
        }
        return newest
    }

    private func modified(_ url: URL?) -> Date {
        guard let url,
              let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]) else {
            return .distantPast
        }
        return values.contentModificationDate ?? .distantPast
    }

    private struct Profile: Sendable {
        var logical: String?
        var shared: Bool
    }

    private func loadProfiles() -> [String: Profile] {
        let directory = root.appendingPathComponent("ChromiumProfiles", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var profiles: [String: Profile] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let physical = (object["physical"] as? String) ?? String(file.lastPathComponent.split(separator: "-").first ?? "")
            guard !physical.isEmpty else { continue }
            profiles[physical] = Profile(
                logical: object["logical"] as? String,
                shared: (object["shared"] as? Bool) ?? false
            )
        }
        return profiles
    }

    private func loadSpaceNames() -> [String: String] {
        let file = root.appendingPathComponent("spaces.json")
        guard let data = try? Data(contentsOf: file),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return [:]
        }
        var names: [String: String] = [:]
        for object in array {
            guard let id = object["id"] as? String else { continue }
            names[id] = (object["name"] as? String).map { Sanitize.displayText($0, maxLength: 100) } ?? "Space"
        }
        return names
    }
}
