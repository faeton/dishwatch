import XCTest
@testable import DishWatch

/// The boot line must read exactly as the CLI's (bootctx_test.go uses the same
/// cases), and a helper that sends none of its keys must cost only this line.
final class BootTextTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: -10 * 3600)!
        return c
    }()

    private func ts(_ d: Int, _ h: Int, _ m: Int) -> Int64 {
        Int64(cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!.timeIntervalSince1970)
    }

    private func text(_ cause: String, from: String = "", ts bootTs: Int64? = nil) -> String? {
        var d = DishData()
        d.firmware = "2026.10.21"
        d.bootTs = bootTs ?? ts(8, 2, 39)
        d.bootCause = cause
        d.bootFromFirmware = from
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 11, minute: 47))!
        return d.bootText(now: now, calendar: cal)
    }

    func testCauses() {
        XCTAssertEqual(text("firmware", from: "2026.10.09.mr88722"), "≈02:39 · firmware update 2026.10.09 → 2026.10.21")
        XCTAssertEqual(text("firmware", from: "2026.10.21.mr89603.1"), "≈02:39 · firmware update 2026.10.21 (rebuild)")
        XCTAssertEqual(text("likelyFirmware"), "≈02:39 · likely firmware update (one was pending)")
        XCTAssertEqual(text("requested"), "≈02:39 · restart requested via DishWatch")
        XCTAssertEqual(text(""), "≈02:39")
        XCTAssertEqual(text("somethingNew"), "≈02:39", "an unknown cause is no cause, not a guess")
    }

    func testEarlierDayCarriesDate() {
        XCTAssertEqual(text("", ts: ts(6, 14, 2)), "≈Nov 6 14:02")
    }

    func testUnknownBootTimeHidesLine() {
        XCTAssertNil(text("firmware", ts: 0))
    }

    func testDecodesLenientlyAndApart() throws {
        let url = Bundle.module.url(forResource: "live-connected", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.module.url(forResource: "live-connected", withExtension: "json")!
        var payload = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        payload.removeValue(forKey: "bootTs")
        payload.removeValue(forKey: "bootCause")
        payload.removeValue(forKey: "bootFromFirmware")
        let without = try JSONDecoder().decode(DishData.self, from: JSONSerialization.data(withJSONObject: payload))
        XCTAssertEqual(without.bootTs, 0)
        XCTAssertNil(without.bootText())

        payload["bootTs"] = 1_793_000_000
        payload["bootCause"] = "requested"
        let with = try JSONDecoder().decode(DishData.self, from: JSONSerialization.data(withJSONObject: payload))
        XCTAssertEqual(with.bootCause, "requested")
        XCTAssertEqual(with.observed != nil, without.observed != nil, "boot keys must not affect the Observed block")
    }
}
