import Foundation
import XCTest

final class BILWatchDiaryLaunchTests: XCTestCase {
  func testExactNavigationOnlyURLsRoundTrip() {
    for destination in [BILWatchDiaryLaunch.diary, .water] {
      XCTAssertEqual(BILWatchDiaryLaunch(url: destination.url), destination)
    }
    XCTAssertEqual(BILWatchDiaryLaunch.diary.anchor, "watch-diary-top")
    XCTAssertEqual(BILWatchDiaryLaunch.water.anchor, "watch-water-actions")
  }

  func testWritePairingAndAccountPayloadsCannotBeOpenedAsRoutes() throws {
    for raw in ["bilwatch://water?amountMl=250", "bilwatch://water?type=water",
                "bilwatch://water?id=operation", "bilwatch://diary?ownerId=other",
                "bilwatch://diary?dayKey=2026-12-03", "bilwatch://water?epoch=scope",
                "bilwatch://pair", "bilwatch://calories", "bilwatch://water/250"] {
      XCTAssertNil(BILWatchDiaryLaunch(url: try XCTUnwrap(URL(string: raw))), raw)
    }
  }

  func testAmbiguousSchemesAuthoritiesPathsAndFragmentsAreRejected() throws {
    for raw in ["https://example.com/water", "bil://water", "bilwatch://user@water",
                "bilwatch://water:443", "bilwatch://water/", "bilwatch://water#record",
                "bilwatch://water?", "bilwatch://water#", "bilwatch://diary/../water",
                "bilwatch://water/%32%35%30", "bilwatch://water.evil.example"] {
      XCTAssertNil(BILWatchDiaryLaunch(url: try XCTUnwrap(URL(string: raw))), raw)
    }
  }

  func testLaunchURLsCarryNoValuesOrIdentity() throws {
    for destination in [BILWatchDiaryLaunch.diary, .water] {
      let components = try XCTUnwrap(URLComponents(url: destination.url, resolvingAgainstBaseURL: false))
      XCTAssertNil(components.query)
      XCTAssertNil(components.fragment)
      XCTAssertNil(components.user)
      XCTAssertNil(components.password)
      XCTAssertNil(components.port)
      XCTAssertTrue(components.path.isEmpty)
    }
  }
}
