#if !SELF_TESTING
import XCTest
@testable import ExitMonitor

final class RegressionTests: XCTestCase {
    func testMonitoringRegressions() { runMonitorTests() }
}
#endif
