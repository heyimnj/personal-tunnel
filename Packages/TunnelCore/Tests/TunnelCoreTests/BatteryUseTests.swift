@testable import TunnelCore
import XCTest

/// 5.0 beta 6: what a day of the VPN costs the battery, in the extension's log and in the copied one.
final class BatteryUseTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)

    func testTrafficGoesToTheNetworkItCameOver() {
        var use = NetworkUse(kind: nil, now: start, down: 1_000_000, up: 0)
        // The first word about the network is no change of it.
        use.change(to: .wifi, now: start.addingTimeInterval(1), down: 1_000_000, up: 0)
        use.change(to: .wifi, now: start.addingTimeInterval(600), down: 9_000_000, up: 0)
        use.change(to: .cellular, now: start.addingTimeInterval(1_800), down: 101_000_000, up: 5_200_000)
        use.change(to: .neither, now: start.addingTimeInterval(3_000), down: 121_000_000, up: 6_200_000)
        use.change(to: .wifi, now: start.addingTimeInterval(3_120), down: 121_000_000, up: 6_200_000)
        XCTAssertEqual(use.take(now: start.addingTimeInterval(3_600), down: 122_500_000, up: 6_300_000),
                       "[net] за 60 мин: Wi-Fi 38 мин ↓101.5 МБ ↑5.3 МБ, сотовая 20 мин ↓20.0 МБ ↑1.0 МБ, без них 2 мин, смен сети 3")
        // The next line begins at nothing, on the network of now.
        XCTAssertEqual(use.take(now: start.addingTimeInterval(7_200), down: 122_600_000, up: 6_300_000),
                       "[net] за 60 мин: Wi-Fi 60 мин ↓0.1 МБ ↑0.0 МБ, сотовая 0 мин ↓0.0 МБ ↑0.0 МБ, без них 0 мин, смен сети 0")
        // Totals that went back (the core is gone) take nothing away.
        XCTAssertTrue(use.take(now: start.addingTimeInterval(7_260), down: 0, up: 0).hasPrefix("[net] за 1 мин: Wi-Fi 1 мин ↓0.0 МБ ↑0.0 МБ"))
    }

    func testPowerLine() {
        let use = ProcessUse(cpu: 100, wakeups: 9_000, fromIdle: 400, energy: 30).since(ProcessUse(cpu: 40, wakeups: 3_800, fromIdle: 90, energy: 17.5))
        XCTAssertEqual(use, ProcessUse(cpu: 60, wakeups: 5_200, fromIdle: 310, energy: 12.5))
        XCTAssertEqual(PowerSpan(minutes: 60.2, slept: 2_460, sleeps: 12, use: use).line,
                       "[power] за 60 мин: телефон спал 41 мин, засыпаний 12, пробуждений процессора 5200, из простоя 310, энергия 12.5 Дж")
        // The system did not say how much energy; the clocks a hair apart are no sleep.
        XCTAssertEqual(PowerSpan(minutes: 23, slept: -0.01, sleeps: 0, use: ProcessUse()).line,
                       "[power] за 23 мин: телефон спал 0 мин, засыпаний 0, пробуждений процессора 0, из простоя 0, энергия — Дж")
        XCTAssertEqual(ProcessUse(cpu: 1).since(ProcessUse(cpu: 5, wakeups: 3)), ProcessUse())
    }

    func testTimeOnScreenByTheHour() {
        // 1 798 002 000 is a whole hour.
        let hour = Date(timeIntervalSince1970: 1_798_002_000)
        var time = ScreenTime()
        time.add(from: hour.addingTimeInterval(-600), to: hour.addingTimeInterval(-540), use: ProcessUse(cpu: 5, energy: 2))
        // Over the hour's end: ten minutes in one, twenty in the other.
        time.add(from: hour.addingTimeInterval(-300), to: hour.addingTimeInterval(600), use: ProcessUse(cpu: 9, energy: 3))
        time.add(from: hour.addingTimeInterval(700), to: hour.addingTimeInterval(700), use: ProcessUse(cpu: 1))
        XCTAssertEqual(time.hours.map(\.number), [499_444, 499_445])
        XCTAssertEqual(time.hours.map(\.visits), [2, 1])
        XCTAssertEqual(time.hours.map(\.seconds), [360, 600])
        XCTAssertEqual(time.hours[0].cpu, 8, accuracy: 0.001)
        XCTAssertEqual(time.hours[1].cpu, 7, accuracy: 0.001)
        XCTAssertEqual(time.lines, [
            "2026-12-23T04:00:00Z 6.0 мин на экране, открытий 2, процессор 8.0 с, энергия 3.0 Дж",
            "2026-12-23T05:00:00Z 10.0 мин на экране, открытий 1, процессор 7.0 с, энергия 2.0 Дж",
        ])
        XCTAssertEqual(ScreenTime.decode(time.encoded()), time)
        XCTAssertNil(ScreenTime.decode(Data("{}".utf8)))
        // Two days are kept.
        time.add(from: hour.addingTimeInterval(48 * 3600), to: hour.addingTimeInterval(48 * 3600 + 60), use: ProcessUse())
        XCTAssertEqual(time.hours.map(\.number), [499_493])
        time.add(from: hour.addingTimeInterval(49 * 3600), to: hour.addingTimeInterval(49 * 3600 + 60), use: ProcessUse())
        XCTAssertEqual(time.hours.count, 2)
        XCTAssertTrue(time.lines[0].hasSuffix("энергия — Дж"), time.lines[0])
        XCTAssertEqual(ScreenTime().lines, [])
    }

    /// The hourly lines outlive the memory lines in the file, and the sessions before the last three in the copy.
    func testHourlyLinesStayInTheLog() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("events-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date(timeIntervalSince1970: 1_798_002_000)
        let hourly = "[net] за 60 мин: Wi-Fi 60 мин"
        TunnelEvents.append("запуск, ядро combined", to: url, date: now.addingTimeInterval(-86_400))
        TunnelEvents.append(hourly, to: url, date: now.addingTimeInterval(-80_000))
        for index in 0 ..< TunnelEvents.keep { TunnelEvents.append("[mem] занято \(index % 40).0 МиБ, пик 45.0 МиБ", to: url, date: now.addingTimeInterval(-70_000 + Double(index))) }
        TunnelEvents.append("остановка, причина 1", to: url, date: now.addingTimeInterval(-60_000))
        for index in 0 ..< 3 { TunnelEvents.append("запуск, ядро combined", to: url, date: now.addingTimeInterval(-300 + Double(index))) }
        let lines = TunnelEvents.read(url)
        XCTAssertEqual(lines.count, TunnelEvents.keep)
        XCTAssertTrue(lines[0].hasSuffix("запуск, ядро combined"))
        XCTAssertTrue(lines[1].hasSuffix(hourly))
        let copied = TunnelEvents.digest(lines, now: now)
        XCTAssertEqual(copied.count, 4)
        XCTAssertTrue(copied[0].hasSuffix(hourly))
        // Not those of the day before yesterday.
        XCTAssertEqual(TunnelEvents.digest(lines, now: now.addingTimeInterval(86_400)).count, 3)
    }

    func testTheHourlyLinesAreTranslated() {
        let saved = (CoreText.translate, CoreText.russian)
        defer { CoreText.translate = saved.0; CoreText.russian = saved.1 }
        var use = NetworkUse(kind: .cellular, now: start)
        let net = use.take(now: start.addingTimeInterval(3_600), down: 20_000_000, up: 1_000_000)
        let power = PowerSpan(minutes: 60, slept: 2_460, sleeps: 12, use: ProcessUse(wakeups: 5_200, fromIdle: 310)).line
        let english = [
            "[net] за %@ мин: Wi-Fi %@ мин ↓%@ МБ ↑%@ МБ, сотовая %@ мин ↓%@ МБ ↑%@ МБ, без них %@ мин, смен сети %@":
                "[net] %@ min: Wi-Fi %@ min ↓%@ MB ↑%@ MB, cellular %@ min ↓%@ MB ↑%@ MB, neither %@ min, network changes %@",
            "[power] за %@ мин: телефон спал %@ мин, засыпаний %@, пробуждений процессора %@, из простоя %@, энергия %@ Дж":
                "[power] %@ min: phone asleep %@ min, fell asleep %@ times, processor wake-ups %@, from idle %@, energy %@ J",
        ]
        CoreText.translate = { english[$0] ?? $0 }
        CoreText.russian = false
        XCTAssertEqual(TunnelText.localize("2026-12-29T08:00:00Z " + net),
                       "2026-12-29T08:00:00Z [net] 60 min: Wi-Fi 0 min ↓0.0 MB ↑0.0 MB, cellular 60 min ↓20.0 MB ↑1.0 MB, neither 0 min, network changes 0")
        XCTAssertEqual(TunnelText.localize(power), "[power] 60 min: phone asleep 41 min, fell asleep 12 times, processor wake-ups 5200, from idle 310, energy — J")
    }
}
