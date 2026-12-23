import XCTest
@testable import Pageworn

final class ScrubClaimTests: XCTestCase {
    func testFirstFingerTakesThePosition() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.tapAllowed)
        XCTAssertTrue(claim.take(.segment))
        XCTAssertEqual(claim.holder, .segment)
        XCTAssertFalse(claim.tapAllowed)
    }

    func testOtherScaleIsRefusedWhileOneHolds() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.segment))
        XCTAssertFalse(claim.take(.book))
        XCTAssertEqual(claim.holder, .segment)
    }

    func testNonHolderLetGoKeepsThePosition() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.segment))
        claim.letGo(.book)
        XCTAssertEqual(claim.holder, .segment)
        XCTAssertFalse(claim.tapAllowed)
    }

    func testHolderLetGoReleasesThePosition() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.book))
        claim.letGo(.book)
        XCTAssertNil(claim.holder)
        XCTAssertTrue(claim.tapAllowed)
    }

    func testRefusedScaleStaysRefusedUntilItsFingersLift() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.segment))
        XCTAssertFalse(claim.take(.book))
        // The holder lets go while the refused finger is still parked on the other bar.
        claim.letGo(.segment)
        XCTAssertFalse(claim.take(.book))
        XCTAssertNil(claim.holder)
        // Every finger lifted from the book bar; a new gesture may take the position.
        claim.released(.book)
        XCTAssertTrue(claim.take(.book))
        XCTAssertEqual(claim.holder, .book)
    }

    func testReleaseOfOneScaleKeepsTheOtherRefused() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.segment))
        XCTAssertFalse(claim.take(.book))
        // Fingers lift from the segment bar; the book bar's refusal is its own and stays.
        claim.released(.segment)
        claim.letGo(.segment)
        XCTAssertFalse(claim.take(.book))
        claim.released(.book)
        XCTAssertTrue(claim.take(.book))
    }

    func testOwnerTakesAgainAfterLetGo() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.segment))
        claim.letGo(.segment)
        XCTAssertTrue(claim.take(.segment))
        XCTAssertEqual(claim.holder, .segment)
    }

    func testTapIsRefusedWhileAnyScaleHolds() {
        var claim = ScrubClaim()
        XCTAssertTrue(claim.take(.book))
        XCTAssertFalse(claim.tapAllowed)
        claim.letGo(.book)
        XCTAssertTrue(claim.tapAllowed)
    }
}
