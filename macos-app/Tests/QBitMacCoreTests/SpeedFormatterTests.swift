import QBitMacCore
import XCTest

final class SpeedFormatterTests: XCTestCase {
    func testZeroAndByteSpeeds() {
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 0), "0 KB/s")
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: -1), "0 KB/s")
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 999), "999 B/s")
    }

    func testKilobyteSpeedsUseWholeUnits() {
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 1_000), "1 KB/s")
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 128_000), "128 KB/s")
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 999_999), "1000 KB/s")
    }

    func testLargerSpeedsUseOneDecimalPlace() {
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 1_330_000), "1.3 MB/s")
        XCTAssertEqual(SpeedFormatter.string(fromBytesPerSecond: 1_000_000_000), "1.0 GB/s")
    }
}
