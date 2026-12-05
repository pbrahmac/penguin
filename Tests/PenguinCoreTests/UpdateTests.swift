import Foundation
import Testing
@testable import PenguinCore

@Suite("Release version and GitHub release metadata")
struct UpdateTests {
    @Test func comparesNumericComponentsNotStrings() {
        #expect(ReleaseVersion.isNewer("v0.1.10", than: "0.1.9"))
        #expect(ReleaseVersion.isNewer("v0.2.0", than: "0.1.99"))
        #expect(ReleaseVersion.isNewer("v1.0", than: "0.9.9"))
        #expect(!ReleaseVersion.isNewer("v0.1.1", than: "0.1.1"))
        #expect(!ReleaseVersion.isNewer("v0.1.0", than: "0.1.1"))
    }

    @Test func toleratesPrefixesAndSuffixes() {
        #expect(ReleaseVersion.display("v0.1.1") == "0.1.1")
        #expect(ReleaseVersion.display("0.1.1") == "0.1.1")
        #expect(ReleaseVersion.isNewer("v0.1.2-beta.1", than: "0.1.1"))
        #expect(!ReleaseVersion.isNewer("v0.1.1-beta.1", than: "0.1.1"))
    }

    @Test func decodesReleaseAndFindsDiskImage() throws {
        let json = """
        {
          "tag_name": "v0.1.2",
          "name": "Penguin 0.1.2",
          "body": "Notes",
          "html_url": "https://github.com/pbrahmac/penguin/releases/tag/v0.1.2",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Penguin-0.1.2.dmg",
              "browser_download_url": "https://github.com/pbrahmac/penguin/releases/download/v0.1.2/Penguin-0.1.2.dmg",
              "size": 123
            },
            {
              "name": "THIRD_PARTY_NOTICES.txt",
              "browser_download_url": "https://github.com/pbrahmac/penguin/releases/download/v0.1.2/THIRD_PARTY_NOTICES.txt",
              "size": 45
            }
          ]
        }
        """.data(using: .utf8)!

        let release = try JSONDecoder().decode(GitHubRelease.self, from: json)
        #expect(release.version == "0.1.2")
        #expect(release.diskImage?.name == "Penguin-0.1.2.dmg")
        #expect(release.diskImage?.size == 123)
        #expect(release.htmlURL.lastPathComponent == "v0.1.2")
    }
}
