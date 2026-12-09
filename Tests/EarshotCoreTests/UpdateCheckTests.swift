// Update check: version compare and GitHub release parsing.
// SPDX-License-Identifier: MIT
@testable import EarshotCore
import XCTest

final class UpdateCheckTests: XCTestCase {
    func testVersionCompare() {
        XCTAssertTrue(UpdateCheck.isNewer("1.1.0", than: "1.0.0"))
        XCTAssertTrue(UpdateCheck.isNewer("v1.10.0", than: "1.9.9"))
        XCTAssertTrue(UpdateCheck.isNewer("2", than: "1.9"))
        XCTAssertFalse(UpdateCheck.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.0.0", than: "1.0.1"))
        XCTAssertFalse(UpdateCheck.isNewer("1.0.0-beta", than: "1.0.0"))
    }

    func json(_ tag: String, url: String, draft: Bool = false, pre: Bool = false) -> Data {
        """
        {"tag_name":"\(tag)","draft":\(draft),"prerelease":\(pre),"body":"Fixes","html_url":"https://github.com/farazfarid/Earshot/releases/tag/\(tag)",
         "assets":[{"name":"Earshot.zip","browser_download_url":"https://github.com/x.zip"},{"name":"Earshot.dmg","browser_download_url":"\(url)"}]}
        """.data(using: .utf8)!
    }

    func testParse() {
        let r = UpdateCheck.parse(json("v1.1.0", url: "https://github.com/farazfarid/Earshot/releases/download/v1.1.0/Earshot.dmg"))
        XCTAssertEqual(r?.version, "1.1.0")
        XCTAssertEqual(r?.dmgURL.lastPathComponent, "Earshot.dmg")
        XCTAssertEqual(r?.notes, "Fixes")
    }

    func testRejectsUnsafeOrUnfinished() {
        XCTAssertNil(UpdateCheck.parse(json("v1.1.0", url: "http://github.com/a.dmg")))
        XCTAssertNil(UpdateCheck.parse(json("v1.1.0", url: "https://evil.example.com/a.dmg")))
        XCTAssertNil(UpdateCheck.parse(json("v1.1.0", url: "file:///tmp/a.dmg")))
        XCTAssertNotNil(UpdateCheck.parse(json("v1.1.0", url: "file:///tmp/a.dmg"), allowFile: true))
        XCTAssertNil(UpdateCheck.parse(json("v1.1.0", url: "https://github.com/a.dmg", draft: true)))
        XCTAssertNil(UpdateCheck.parse(json("v1.1.0", url: "https://github.com/a.dmg", pre: true)))
        XCTAssertNil(UpdateCheck.parse(Data("{}".utf8)))
    }
}
