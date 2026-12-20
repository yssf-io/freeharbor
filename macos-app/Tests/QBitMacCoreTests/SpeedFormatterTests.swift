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

    func testByteCountsAvoidZeroKBAndFormatUnits() {
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: 0), "0 B")
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: -42), "0 B")
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: 512), "512 B")
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: 256_000), "256 KB")
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: 12_500_000), "12.5 MB")
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: 4_700_000_000), "4.70 GB")
        XCTAssertEqual(SpeedFormatter.string(fromByteCount: 1_500_000_000_000), "1.50 TB")
    }
}
