@testable import StudyLock
import XCTest

final class ReleaseVersionTests: XCTestCase {
    func testStableAndPrereleaseTagParsing() throws {
        let stable = try AppVersionParser.parse(tag: "v1.0.0")
        XCTAssertEqual(stable.rawTag, "v1.0.0")
        XCTAssertEqual(stable.marketingVersion, "1.0.0")
        XCTAssertNil(stable.prereleaseIdentifier)
        XCTAssertFalse(stable.isPrerelease)

        let beta = try AppVersionParser.parse(tag: "v1.0.0-beta.1")
        XCTAssertEqual(beta.rawTag, "v1.0.0-beta.1")
        XCTAssertEqual(beta.marketingVersion, "1.0.0")
        XCTAssertEqual(beta.prereleaseIdentifier, "beta.1")
        XCTAssertTrue(beta.isPrerelease)
    }

    func testInvalidTagsAreRejected() {
        let invalidTags = ["1.0.0", "v1.0", "v1.0.0-", "v1.0.beta", "release-1", ""]
        for tag in invalidTags {
            XCTAssertThrowsError(try AppVersionParser.parse(tag: tag), "Expected error for tag: \(tag)")
        }
    }

    func testAppVersionInfoFormatsInfoDictionaryCleanly() {
        let prerelease = AppVersionInfo.from(infoDictionary: [
            "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "42",
            "StudyLockReleaseTag": "v1.0.0-beta.1"
        ])
        XCTAssertEqual(prerelease.marketingVersion, "1.0.0")
        XCTAssertEqual(prerelease.buildNumber, "42")
        XCTAssertEqual(prerelease.releaseTag, "v1.0.0-beta.1")
        XCTAssertEqual(prerelease.formattedDisplay, "v1.0.0-beta.1 (Build 42)")

        let fallback = AppVersionInfo.from(infoDictionary: nil)
        XCTAssertEqual(fallback.formattedDisplay, "v0.1.0 (Build 1)")
    }
}
