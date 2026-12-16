import XCTest
@testable import AbacaMirrorCore

/// Placeholder test to validate the test target builds and links correctly.
final class AbacaMirrorCoreTests: XCTestCase {
    func testCoreLibraryVersion() {
        XCTAssertEqual(AbacaMirrorCore.version, "1.4.1")
    }
}
