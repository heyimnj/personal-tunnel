import Foundation
import TunnelCore

/// 3.7 beta 1 (the owner: first of the 3.7 notes, in «Диагностика»): the speed of the
/// connection one way — bytes from or to speed.cloudflare.com for up to 8 s, along
/// the route the app's own traffic takes (the tunnel while it runs). Nothing is kept:
/// the bytes are counted and dropped.
final class SpeedTest {
    enum Direction { case download, upload }

    struct Result {
        let mbps: Double
        let bytes: Int64
        let seconds: Double
    }

    struct Failure: Error {
        let reason: String
        /// The service answered, but would not serve (HTTP 403, 429, 5xx): the connection works.
        var refused = false
    }

    static let host = "speed.cloudflare.com"
    /// Before a refused request is sent once more.
    private static let pause: UInt64 = 2_000_000_000

    private let direction: Direction
    private let progress: @MainActor (Double) -> Void
    private let lock = NSLock()
    private var current: SpeedRequest?
    private var cancelled = false

    /// `progress`: the rate of the last second, on the main thread, at most four times a second.
    init(_ direction: Direction, progress: @escaping @MainActor (Double) -> Void) {
        self.direction = direction
        self.progress = progress
    }

    /// 5.0 beta 3 (the owner's report: «HTTP 403», and 94.6 Mbit/s a minute later): the service
    /// refuses a request now and then; it is asked once more, over a new connection.
    func run() async throws -> Result {
        do {
            return try await attempt()
        } catch let failure as Failure where failure.refused {
            try? await Task.sleep(nanoseconds: Self.pause)
            return try await attempt()
        }
    }

    private func attempt() async throws -> Result {
        let request = SpeedRequest(direction, progress: progress)
        guard take(request) else { throw Failure(reason: L("Отменено")) }
        return try await request.run()
    }

    private func take(_ request: SpeedRequest) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        current = request
        return !cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let request = current
        lock.unlock()
        request?.cancel()
    }
}

/// One request of the speed test, counted.
private final class SpeedRequest: NSObject, URLSessionDataDelegate {
    private typealias Failure = SpeedTest.Failure

    private static let duration: TimeInterval = 8
    /// More than 8 s carry on most lines; a faster one ends early, measured all the same.
    /// 3.7 beta 2: under 100 MB — the server answers 100 000 000 and more with HTTP 403.
    private static let downloadBytes = 90_000_000
    private static let uploadBytes = 30_000_000
    /// No first byte by then: the test fails.
    private static let connectTimeout: TimeInterval = 10

    private let direction: SpeedTest.Direction
    private let progress: @MainActor (Double) -> Void
    private let lock = NSLock()
    private var meter = SpeedMeter()
    private var first: Date?
    private var baseline: Int64 = 0
    private var lastReport = Date.distantPast
    private var session: URLSession?
    private var continuation: CheckedContinuation<SpeedTest.Result, Error>?
    private var cancelled = false

    init(_ direction: SpeedTest.Direction, progress: @escaping @MainActor (Double) -> Void) {
        self.direction = direction
        self.progress = progress
    }

    func run() async throws -> SpeedTest.Result {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<SpeedTest.Result, Error>) in
            lock.lock()
            if cancelled {
                lock.unlock()
                continuation.resume(throwing: Failure(reason: L("Отменено")))
                return
            }
            self.continuation = continuation
            let configuration = URLSessionConfiguration.ephemeral
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.urlCache = nil
            configuration.timeoutIntervalForRequest = Self.connectTimeout
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .userInitiated
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            self.session = session
            lock.unlock()
            let task: URLSessionTask
            switch direction {
            case .download:
                var request = URLRequest(url: URL(string: "https://\(SpeedTest.host)/__down?bytes=\(Self.downloadBytes)")!)
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                task = session.dataTask(with: request)
            case .upload:
                var request = URLRequest(url: URL(string: "https://\(SpeedTest.host)/__up")!)
                request.httpMethod = "POST"
                request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                task = session.uploadTask(with: request, from: Data(count: Self.uploadBytes))
            }
            task.resume()
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + Self.connectTimeout) { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let started = self.first != nil
                self.lock.unlock()
                if !started { self.finish(failure: ProbeFailure.timeout.title) }
            }
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        finish(failure: L("Отменено"))
    }

    // MARK: Counting

    /// The running total; the clock starts at the first byte.
    private func count(total: Int64) {
        let now = Date()
        lock.lock()
        if first == nil {
            first = now
            baseline = total
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + Self.duration) { [weak self] in self?.finish(failure: nil) }
        }
        meter.add(seconds: now.timeIntervalSince(first ?? now), bytes: total - baseline)
        var report: Double?
        if now.timeIntervalSince(lastReport) >= 0.25, meter.seconds >= 0.3 {
            lastReport = now
            report = meter.currentMbps
        }
        lock.unlock()
        if let report { Task { @MainActor in self.progress(report) } }
    }

    private var received: Int64 = 0

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 5.0 beta 3: the upload's code too — refused, it ended with «Нет данных».
        guard (200..<300).contains(code) else {
            completionHandler(.cancel)
            finish(failure: "HTTP \(code)", refused: true)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard direction == .download else { return }
        received += Int64(data.count)
        count(total: received)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard direction == .upload else { return }
        count(total: totalBytesSent)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(failure: error?.localizedDescription)
    }

    /// Once: the figure if anything was measured, else the reason. A refused request has no
    /// figure: what it had sent by then went into the phone's own buffers.
    private func finish(failure: String?, refused: Bool = false) {
        lock.lock()
        guard let continuation else { lock.unlock(); return }
        self.continuation = nil
        let measured = meter.steadyMbps
        let result = SpeedTest.Result(mbps: measured ?? 0, bytes: meter.bytes, seconds: meter.seconds)
        let session = self.session
        self.session = nil
        let stopped = cancelled
        let long = meter.seconds >= 0.3
        lock.unlock()
        // Breaks the session's hold on its delegate.
        session?.invalidateAndCancel()
        if !stopped, !refused, let measured, measured > 0, long {
            continuation.resume(returning: result)
        } else {
            continuation.resume(throwing: Failure(reason: failure ?? L("Нет данных"), refused: refused && !stopped))
        }
    }
}
