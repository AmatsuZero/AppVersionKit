import AppVersionKit
import XCTest

private struct Fixed: AppVersionProvider { let currentVersion: AppVersion }

@available(iOS 17, *)
@AppAvailable(min: "2.0.0", onUnavailable: .skip)
private func osFirst(_ values: inout [Int]) { values.append(1) }

@AppAvailable(min: "2.0.0", onUnavailable: .skip)
@available(iOS 17, *)
private func osSecond(_ values: inout [Int]) { values.append(2) }

final class AvailabilityCompositionTests: XCTestCase {
    func testBothAttributeOrders() throws {
        guard #available(iOS 17, *) else { throw XCTSkip("Requires iOS 17") }
        var values: [Int] = []
        for version in [AppVersion(1, 9, 9), AppVersion(2, 0, 0)] {
            AppVersionRuntime.withProvider(Fixed(currentVersion: version)) {
                osFirst(&values)
                osSecond(&values)
            }
            XCTAssertEqual(values, version.major == 1 ? [] : [1, 2])
        }
    }
}
