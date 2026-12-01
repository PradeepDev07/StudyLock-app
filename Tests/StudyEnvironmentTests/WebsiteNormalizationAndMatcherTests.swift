import XCTest
@testable import StudyLock

final class WebsiteNormalizationAndMatcherTests: XCTestCase {
    func testWebsiteNormalizationCases() throws {
        let bare = try WebsiteNormalization.normalizeAllowlistInput("github.com").get()
        XCTAssertEqual(bare.asciiHost, "github.com")

        let http = try WebsiteNormalization.normalizeAllowlistInput("http://developer.apple.com/documentation").get()
        XCTAssertEqual(http.asciiHost, "developer.apple.com")

        let httpsUpperPortSlash = try WebsiteNormalization.normalizeAllowlistInput("  HTTPS://DOCS.GITHUB.COM:443/en/get-started/  ").get()
        XCTAssertEqual(httpsUpperPortSlash.asciiHost, "docs.github.com")

        let trailingDot = try WebsiteNormalization.normalizeAllowlistInput("stackoverflow.com.").get()
        XCTAssertEqual(trailingDot.asciiHost, "stackoverflow.com")

        let queryNoSlash = try WebsiteNormalization.normalizeAllowlistInput("khanacademy.org?course=math#top").get()
        XCTAssertEqual(queryNoSlash.asciiHost, "khanacademy.org")

        // Userinfo injection must resolve to the actual destination host, not `github.com`.
        let userinfo = try WebsiteNormalization.normalizeAllowlistInput("https://github.com@evil.example/login").get()
        XCTAssertEqual(userinfo.asciiHost, "evil.example")

        // Internationalized domain name converts safely to Punycode ASCII.
        let idn = try WebsiteNormalization.normalizeAllowlistInput("https://bücher.example/read").get()
        XCTAssertEqual(idn.asciiHost, "xn--bcher-kva.example")
        XCTAssertTrue(idn.isInternationalized)
    }

    func testInvalidDomainsIPsAndUnsupportedSchemesAreRejected() {
        let invalidInputs = [
            "",
            "   ",
            "localhost",
            "not a domain",
            "-leading.com",
            "trailing-.com",
            "double..dot.com",
            "999.999.999.999",
            "javascript:alert(1)",
            "file:///etc/passwd",
            "data:text/html,<script>",
            "127.0.0.1",
            "192.168.1.10",
            "[::1]"
        ]

        for input in invalidInputs {
            if case .success = WebsiteNormalization.normalizeAllowlistInput(input) {
                XCTFail("Expected input '\(input)' to be rejected")
            }
        }
    }

    func testWebsiteMatchingSecurityAndSubdomainPolicies() throws {
        let exactRule = AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .exactOnly)
        let wwwRule = AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .exactAndWWW)
        let subRule = AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)

        // Exact policy
        XCTAssertTrue(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://github.com/apple")), against: [exactRule]).isAllowed)
        XCTAssertFalse(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://www.github.com")), against: [exactRule]).isAllowed)
        XCTAssertFalse(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://gist.github.com")), against: [exactRule]).isAllowed)

        // Exact + www policy
        XCTAssertTrue(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://github.com")), against: [wwwRule]).isAllowed)
        XCTAssertTrue(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://www.github.com")), against: [wwwRule]).isAllowed)
        XCTAssertFalse(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://gist.github.com")), against: [wwwRule]).isAllowed)

        // Include subdomains policy
        XCTAssertTrue(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://github.com")), against: [subRule]).isAllowed)
        XCTAssertTrue(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://www.github.com")), against: [subRule]).isAllowed)
        XCTAssertTrue(WebsiteAllowlistMatcher.evaluate(url: try XCTUnwrap(URL(string: "https://gist.github.com")), against: [subRule]).isAllowed)

        // Attack vectors MUST all fail against github.com (even with includeSubdomains)
        let attacks = [
            "https://evilgithub.com",
            "https://github.com.evil.example",
            "https://evil.example/github.com",
            "https://github.com@evil.example/path",
            "http://127.0.0.1/github.com",
            "javascript://github.com/%0aalert(1)",
            "file:///github.com"
        ]

        for attack in attacks {
            let url = try XCTUnwrap(URL(string: attack))
            XCTAssertFalse(
                WebsiteAllowlistMatcher.evaluate(url: url, against: [subRule]).isAllowed,
                "Attack URL '\(attack)' must never match github.com"
            )
        }
    }
}
