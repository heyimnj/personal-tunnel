import XCTest
@testable import TunnelCore

final class TunnelHealthTests: XCTestCase {
    func testEventsKeepTheLastLines() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("events-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        for index in 0 ..< TunnelEvents.keep + 5 { TunnelEvents.append("line \(index)\nnext", to: url) }
        let lines = TunnelEvents.read(url)
        XCTAssertEqual(lines.count, TunnelEvents.keep)
        XCTAssertTrue(lines.first?.hasSuffix("line 5 next") ?? false)
        XCTAssertTrue(lines.last?.hasSuffix("line \(TunnelEvents.keep + 4) next") ?? false)
    }

    func testMemoryLineAndRoundTrip() {
        let sample = MemorySample(used: 21.44, peak: 25, available: 28.6, date: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(sample.line, "[mem] занято 21.4 МиБ, пик 25.0 МиБ, доступно 28.6 МиБ")
        XCTAssertEqual(MemorySample.decode(sample.encoded()), sample)
        XCTAssertFalse(sample.isNearLimit)
        XCTAssertTrue(MemorySample(used: 47, peak: 48, available: 2).isNearLimit)
        XCTAssertEqual(MemorySample(used: 1, peak: 2, available: 0).line, "[mem] занято 1.0 МиБ, пик 2.0 МиБ")
    }

    /// 3.12.1: the extension's hourly line — processor time and traffic.
    func testUsageSpanLine() {
        let span = UsageSpan(minutes: 60.4, cpuSeconds: 12.34, down: 150_249_000, up: 3_100_000)
        XCTAssertEqual(span.line, "[cpu] за 60 мин: процессор 12.3 с, трафик ↓150.2 МБ ↑3.1 МБ")
        XCTAssertEqual(UsageSpan(minutes: 61, cpuSeconds: 0, down: -5, up: 0).line, "[cpu] за 61 мин: процессор 0.0 с, трафик ↓0.0 МБ ↑0.0 МБ")
    }

    /// 4.0.5: when the core is started again because of its processor time.
    func testCoreLoadFaults() {
        func fault(_ cpu: Double, collecting: Double, megabytes: Double, minutes: Double = 10) -> CoreLoad.Fault? {
            CoreLoad(span: minutes * 60, cpu: cpu, collecting: collecting, bytes: Int64(megabytes * 1_000_000)).fault
        }
        // The owner's log of 17.12: a backup going out, Go collecting without a pause.
        XCTAssertEqual(fault(817, collecting: 760, megabytes: 190), .collecting)
        // The same at night, with nothing going through.
        XCTAssertEqual(fault(183, collecting: 170, megabytes: 0.4), .collecting)
        XCTAssertEqual(fault(183, collecting: 3, megabytes: 0.4), .idle)
        XCTAssertEqual(fault(500, collecting: 20, megabytes: 100), .spinning)
        // A backup at full speed: the processor goes on the traffic, the core is left alone.
        XCTAssertNil(fault(420, collecting: 30, megabytes: 9_000))
        XCTAssertNil(fault(310, collecting: 25, megabytes: 1_500))
        // Ordinary hours (at most 64 s in sixty minutes in the owner's logs).
        XCTAssertNil(fault(12, collecting: 1, megabytes: 60))
        XCTAssertNil(fault(1, collecting: 0, megabytes: 0.1))
        // Go's estimate without the processor time to go with it.
        XCTAssertNil(fault(4, collecting: 400, megabytes: 1))
        // Too short to say; a longer watch asks for more in proportion.
        XCTAssertNil(fault(400, collecting: 390, megabytes: 1, minutes: 7))
        XCTAssertNil(fault(125, collecting: 5, megabytes: 1, minutes: 11))
        XCTAssertEqual(fault(135, collecting: 5, megabytes: 1, minutes: 11), .idle)
    }

    func testCoreLoadLines() {
        let load = CoreLoad(span: 601, cpu: 816.8, collecting: 760.2, bytes: 190_400_000)
        XCTAssertEqual(load.line(.collecting, details: "gc=96000"), "[cpu] 817 с процессора за 10 мин, из них сборка мусора 760 с: ядро запускается заново (gc=96000)")
        XCTAssertEqual(load.line(.idle, details: "gc=1"), "[cpu] 817 с процессора за 10 мин почти без трафика: ядро запускается заново (gc=1)")
        XCTAssertEqual(load.line(.spinning, details: "gc=1"), "[cpu] 817 с процессора за 10 мин при трафике 190 МБ: ядро запускается заново (gc=1)")
    }

    /// 3.0.6: memory is sampled every 15 s but written only when it moves.
    func testMemoryLineIsWrittenWhenItMoves() {
        let start = Date(timeIntervalSince1970: 1_000)
        let logged = MemorySample(used: 30, peak: 31, available: 20, date: start)
        XCTAssertFalse(MemorySample(used: 30.6, peak: 31.5, available: 19.4, date: start.addingTimeInterval(15)).differs(from: logged))
        XCTAssertTrue(MemorySample(used: 31.2, peak: 31.5, available: 18.8, date: start.addingTimeInterval(15)).differs(from: logged))
        XCTAssertTrue(MemorySample(used: 30, peak: 32.1, available: 20, date: start.addingTimeInterval(15)).differs(from: logged))
        XCTAssertTrue(MemorySample(used: 30, peak: 31, available: 20, date: start.addingTimeInterval(600)).differs(from: logged))
    }

    func testCrashCausePrefersCoreThenMemoryThenSystem() {
        let near = MemorySample(used: 47, peak: 48, available: 2)
        XCTAssertEqual(CrashReport.text(startedAt: nil, systemReason: "x", memory: near, events: [], coreCrash: "panic: boom").cause, "Ядро завершилось с ошибкой.")
        XCTAssertTrue(CrashReport.text(startedAt: nil, systemReason: "x", memory: near, events: [], coreCrash: nil).cause.contains("памяти"))
        XCTAssertEqual(CrashReport.text(startedAt: nil, systemReason: "x", memory: nil, events: [], coreCrash: nil).cause, "x")
        let report = CrashReport.text(startedAt: Date(), systemReason: nil, memory: near, events: ["a", "b"], coreCrash: "panic: boom")
        XCTAssertTrue(report.details.contains("panic: boom"))
        XCTAssertTrue(report.details.contains("a\nb"))
        XCTAssertTrue(report.details.contains("[mem]"))
    }

    func testExpectedEnds() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let line = { (offset: TimeInterval, text: String) -> String in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.string(from: start.addingTimeInterval(offset)) + " " + text
        }
        // An unexplained end is reported.
        XCTAssertFalse(CrashReport.isExpectedEnd(startedAt: start, startedBuild: "252", currentBuild: "252", bootTime: start.addingTimeInterval(-600),
                                                 events: [line(0, "запуск, ядро combined"), line(60, "[mem] used 30 MiB")]))
        // An update replaced the extension.
        XCTAssertTrue(CrashReport.isExpectedEnd(startedAt: start, startedBuild: "252", currentBuild: "253", bootTime: nil, events: []))
        // The device restarted after the start.
        XCTAssertTrue(CrashReport.isExpectedEnd(startedAt: start, startedBuild: nil, currentBuild: "253", bootTime: start.addingTimeInterval(60), events: []))
        // The extension logged its stop after this start.
        XCTAssertTrue(CrashReport.isExpectedEnd(startedAt: start, startedBuild: "253", currentBuild: "253", bootTime: nil,
                                                events: [line(0, "запуск, ядро combined"), line(30, "остановка, причина 9")]))
        // A stop before this start does not count.
        XCTAssertFalse(CrashReport.isExpectedEnd(startedAt: start, startedBuild: "253", currentBuild: "253", bootTime: nil,
                                                 events: [line(-30, "остановка, причина 1"), line(0, "запуск, ядро combined")]))
    }
}
