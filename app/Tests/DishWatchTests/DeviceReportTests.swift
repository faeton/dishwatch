import XCTest
@testable import DishWatch

final class DeviceReportTests: XCTestCase {

    private func row(_ id: String, name: String = "", ip: String = "", mac: String = "", iface: String = "RF_5GHZ",
                     online: Bool = true, down: Double? = nil, up: Double? = nil,
                     rateApprox: Bool = false, downBytes: Double = 0, approx: Bool = false) -> DeviceRow {
        DeviceRow(id: id, name: name, ip: ip, mac: mac, iface: iface, online: online, downMbps: down, upMbps: up,
                  rateApprox: rateApprox, downBytes: downBytes, upBytes: 0, approx: approx)
    }

    /// The exact shape the helper sends, including a wired row with no rates.
    func testDecodesTheHelperAnswer() throws {
        let json = #"""
        {"since":1793831134,"devices":[
          {"id":"1263020739","name":"iPhone","ip":"192.168.1.27","mac":"22:fd:ac:XX:XX:XX","iface":"RF_5GHZ","online":true,
           "downMbps":0.0003,"upMbps":0.0004,"rateApprox":false,"downBytes":0,"upBytes":0,"approx":false},
          {"id":"1898890824","name":"","ip":"192.168.1.211","mac":"fa:96:34:XX:XX:XX","iface":"ETH","online":true,
           "rateApprox":false,"downBytes":0,"upBytes":0,"approx":false}]}
        """#
        let r = try JSONDecoder().decode(DeviceReport.self, from: Data(json.utf8))
        XCTAssertEqual(r.since, 1793831134)
        XCTAssertEqual(r.devices.count, 2)
        XCTAssertEqual(r.devices[0].label, "iPhone")
        XCTAssertEqual(r.devices[1].label, "192.168.1.211")
        XCTAssertNil(r.devices[1].downMbps)
    }

    func testRateWords() {
        XCTAssertEqual(row("a", online: false).rateText, "away")
        XCTAssertEqual(row("a").rateText, "—", "no reading is not the same as idle")
        XCTAssertEqual(row("a", down: 1e-10, up: 0).rateText, "idle")
        XCTAssertEqual(row("a", down: 1.13, up: 0.25).rateText, "↓ 1.1  ↑ 0.2 Mbps")
        XCTAssertEqual(row("a", down: 229.9, up: 4.4).rateText, "↓ 230  ↑ 4.4 Mbps")
        XCTAssertEqual(row("a", down: 13, up: 2, rateApprox: true).rateText, "↓ ~13.0  ↑ ~2.0 Mbps")
    }

    func testLabels() {
        XCTAssertEqual(row("a", ip: "192.168.1.5").label, "192.168.1.5")
        XCTAssertEqual(row("a").label, "Unnamed device")
        XCTAssertEqual(row("a", iface: "ETH").linkLabel, "Wired")
        XCTAssertEqual(row("a", iface: "RF_2GHZ").linkLabel, "2.4 GHz")
        XCTAssertEqual(row("a", iface: "RF_5GHZ_HIGH").linkLabel, "5 GHz")
        XCTAssertEqual(row("a", iface: "SOMETHING_NEW").linkLabel, "", "no guessing at a new enum value")
    }

    func testMacHintOnlyForShortNames() {
        let mac = "22:fd:ac:XX:XX:XX"
        XCTAssertEqual(row("a", name: "iPhone", mac: mac).macHint, "22:fd:ac", "masked groups are noise")
        XCTAssertEqual(row("a", name: "12345678", mac: mac).macHint, "22:fd:ac", "at the limit")
        XCTAssertEqual(row("a", name: "123456789", mac: mac).macHint, "", "past the limit")
        XCTAssertEqual(row("a", ip: "192.168.1.5", mac: mac).macHint, "", "an IP row is already unique")
        XCTAssertEqual(row("a", name: "iPhone", mac: "22:fd:ac:01:02:03").macHint, "22:fd:ac:01:02:03")
        XCTAssertEqual(row("a", name: "iPhone").macHint, "", "no MAC reported")
    }

    func testBusiestIgnoresIdleAndAway() {
        var r = DeviceReport(since: 0, devices: [row("idle", down: 0.001), row("gone", online: false, down: 90)])
        XCTAssertNil(r.busiest)
        r.devices.append(row("busy", down: 4))
        XCTAssertEqual(r.busiest?.id, "busy")
    }

    func testShareUsesLiveSpeedWhenTwoAreDownloading() throws {
        let r = DeviceReport(since: 0, devices: [
            row("a", down: 30, downBytes: 1), row("b", down: 10, downBytes: 999), row("c", down: 0),
        ])
        let s = try XCTUnwrap(r.share)
        XCTAssertTrue(s.isLive)
        XCTAssertEqual(s.segments.map(\.id), ["a", "b"])
        XCTAssertEqual(s.segments[0].fraction, 0.75, accuracy: 1e-9)
    }

    func testShareFallsBackToTotalsWhenIdle() throws {
        let r = DeviceReport(since: 0, devices: [
            row("a", down: 0, downBytes: 100), row("b", online: false, downBytes: 300),
        ])
        let s = try XCTUnwrap(r.share)
        XCTAssertFalse(s.isLive)
        XCTAssertEqual(s.segments.map(\.id), ["b", "a"])
    }

    /// One busy device filling the bar says nothing, and falling back to totals
    /// there would show a bar disagreeing with the only live reading on screen.
    func testNoShareWithNothingToCompare() {
        XCTAssertNil(DeviceReport(since: 0, devices: [row("a", downBytes: 500)]).share)
        XCTAssertNil(DeviceReport(since: 0, devices: [
            row("a", down: 50, downBytes: 10), row("b", down: 0, downBytes: 900),
        ]).share)
        XCTAssertNil(DeviceReport(since: 0, devices: [row("a"), row("b")]).share, "all zero")
    }

    func testShareMergesTheLongTail() throws {
        let rows = (1...6).map { row("d\($0)", down: Double($0)) }
        let s = try XCTUnwrap(DeviceReport(since: 0, devices: rows).share)
        XCTAssertEqual(s.segments.count, DeviceShare.maxNamed + 1)
        XCTAssertNil(s.segments.last?.id)
        XCTAssertEqual(s.segments.reduce(0) { $0 + $1.fraction }, 1, accuracy: 1e-9)
    }

    func testFootnoteFlags() {
        XCTAssertTrue(DeviceReport.sample.hasWired)
        XCTAssertTrue(DeviceReport.sample.hasApprox)
        let wifi = DeviceReport(since: 0, devices: [row("a")])
        XCTAssertFalse(wifi.hasWired)
        XCTAssertFalse(wifi.hasApprox)
    }
}
