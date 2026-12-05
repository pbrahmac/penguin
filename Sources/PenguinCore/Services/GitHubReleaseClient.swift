import Foundation

/// The subset of GitHub's release JSON Penguin needs.
public struct GitHubRelease: Sendable, Decodable, Equatable {
    public struct Asset: Sendable, Decodable, Equatable {
        public let name: String
        public let browserDownloadURL: URL
        public let size: Int

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }

        public init(name: String, browserDownloadURL: URL, size: Int) {
            self.name = name
            self.browserDownloadURL = browserDownloadURL
            self.size = size
        }
    }

    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: URL
    public let isDraft: Bool
    public let isPrerelease: Bool
    public let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case isDraft = "draft"
        case isPrerelease = "prerelease"
        case assets
    }

    public init(
        tagName: String,
        name: String?,
        body: String?,
        htmlURL: URL,
        isDraft: Bool,
        isPrerelease: Bool,
        assets: [Asset]
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.isDraft = isDraft
        self.isPrerelease = isPrerelease
        self.assets = assets
    }

    /// `0.1.1` for a `v0.1.1` tag.
    public var version: String { ReleaseVersion.display(tagName) }

    /// The first disk image attached to the release, if any.
    public var diskImage: Asset? {
        assets.first { $0.name.lowercased().hasSuffix(".dmg") }
    }
}

/// Reads the latest published release from the public GitHub Releases API.
public struct GitHubReleaseClient: Sendable {
    public enum Failure: LocalizedError, Sendable, Equatable {
        case notFound(String)
        case rateLimited
        case httpStatus(Int)
        case invalidResponse
        case decoding

        public var errorDescription: String? {
            switch self {
            case .notFound(let repository):
                return "No public releases were found for \(repository)."
            case .rateLimited:
                return "GitHub is rate-limiting update checks. Try again later."
            case .httpStatus(let code):
                return "GitHub returned HTTP \(code)."
            case .invalidResponse:
                return "GitHub returned an unexpected response."
            case .decoding:
                return "GitHub's release information could not be read."
            }
        }
    }

    private let repository: String
    private let session: URLSession

    public init(repository: String, session: URLSession = .shared) {
        self.repository = repository
        self.session = session
    }

    public func latestRelease(userAgent: String) async throws -> GitHubRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw Failure.notFound(repository)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw error
        }

        guard let http = response as? HTTPURLResponse else {
            throw Failure.invalidResponse
        }
        switch http.statusCode {
        case 200:
            break
        case 404:
            throw Failure.notFound(repository)
        case 403, 429:
            throw Failure.rateLimited
        default:
            throw Failure.httpStatus(http.statusCode)
        }

        do {
            return try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw Failure.decoding
        }
    }
}
