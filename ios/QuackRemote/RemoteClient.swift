import Foundation
import UIKit

/// Reads the PC agent's length-prefixed JPEG frames (4-byte big-endian length,
/// then one JPEG) from GET /paddle.
final class RemoteFrameReader: NSObject, URLSessionDataDelegate {
    var onFrame: ((UIImage) -> Void)?
    var onFailure: ((String) -> Void)?

    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var buffer = Data()
    private let limit = 8_000_000

    func start(url: URL) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = .greatestFiniteMagnitude
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        task = session?.dataTask(with: url)
        task?.resume()
    }

    func stop() {
        task?.cancel()
        session?.invalidateAndCancel()
        task = nil
        session = nil
        buffer.removeAll()
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let message = http.statusCode == 401
                ? "The pairing token was rejected."
                : "The PC refused the stream (HTTP \(http.statusCode))."
            onFailure?(message)
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        buffer.append(data)
        drain()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, (error as NSError).code != NSURLErrorCancelled {
            onFailure?(error.localizedDescription)
        }
    }

    private func drain() {
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 3, length < limit else {
                buffer.removeAll()
                onFailure?("The stream sent an impossible frame.")
                return
            }
            guard buffer.count >= 4 + length else { return }

            let start = buffer.index(buffer.startIndex, offsetBy: 4)
            let end = buffer.index(start, offsetBy: length)
            let jpeg = buffer.subdata(in: start..<end)
            buffer.removeSubrange(buffer.startIndex..<end)

            guard let image = UIImage(data: jpeg) else { continue }
            onFrame?(image)
        }
    }
}

/// Talks to the PC agent: screen stream in, mouse and keyboard messages out.
/// Every request carries the pairing token as ?token=.
@MainActor
final class RemoteClient: ObservableObject {
    @Published private(set) var frame: UIImage?
    @Published private(set) var framesPerSecond: Double = 0
    @Published private(set) var isStreaming = false
    @Published private(set) var statusText = ""
    @Published private(set) var errorText: String?

    let baseURL: URL
    let token: String

    /// 0.25 ... 3.0
    var scrollSpeed: Double = 1.0
    /// 10 ... 100: percent of pointer moves that are sent.
    var sendPercent: Double = 100

    private var reader: RemoteFrameReader?
    private var received = 0
    private var windowStart = Date()
    private var moveAccumulator = 0.0
    private var scrollAccumulator = 0.0
    private let session: URLSession

    init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.timeoutIntervalForRequest = 5
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: configuration)
    }

    private var cleanBase: URL {
        var text = baseURL.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return URL(string: text) ?? baseURL
    }

    private func endpoint(_ name: String, extra: [URLQueryItem] = []) -> URL? {
        let target = cleanBase.appendingPathComponent(name)
        guard var components = URLComponents(url: target, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [URLQueryItem(name: "token", value: token)] + extra
        return components.url
    }

    // MARK: stream

    func start() {
        guard reader == nil else { return }
        guard !token.isEmpty else {
            errorText = "Enter the pairing token from the PC agent."
            return
        }
        guard let url = endpoint("paddle", extra: [
            URLQueryItem(name: "width", value: "1280"),
            URLQueryItem(name: "fps", value: "20"),
            URLQueryItem(name: "q", value: "8")
        ]) else {
            errorText = "The server address is not valid."
            return
        }

        let reader = RemoteFrameReader()
        reader.onFrame = { [weak self] image in
            Task { @MainActor in self?.accept(image) }
        }
        reader.onFailure = { [weak self] message in
            Task { @MainActor in self?.fail(message) }
        }
        reader.start(url: url)
        self.reader = reader
        isStreaming = true
        errorText = nil
        statusText = "connecting"
        windowStart = Date()
        received = 0
    }

    func stop() {
        reader?.stop()
        reader = nil
        isStreaming = false
        frame = nil
        framesPerSecond = 0
    }

    private func accept(_ image: UIImage) {
        frame = image
        received += 1
        let elapsed = Date().timeIntervalSince(windowStart)
        if elapsed >= 1 {
            framesPerSecond = Double(received) / elapsed
            received = 0
            windowStart = Date()
            statusText = "live \u{00B7} \(Int(framesPerSecond.rounded())) fps"
        }
    }

    private func fail(_ message: String) {
        errorText = message
        isStreaming = false
        statusText = "offline"
    }

    // MARK: input

    /// Fire-and-forget POST to /input. Gestures already arrive at touch rate.
    func send(_ payload: [String: Any]) {
        guard let url = endpoint("input") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 4
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        session.dataTask(with: request).resume()
    }

    func sendMove(x: Double, y: Double) {
        if sendPercent < 100 {
            moveAccumulator += sendPercent
            if moveAccumulator < 100 { return }
            moveAccumulator = 0
        }
        send(["t": "move", "x": x, "y": y])
    }

    func sendClick(button: Int, x: Double? = nil, y: Double? = nil) {
        var payload: [String: Any] = ["t": "click", "b": button]
        if let x, let y {
            payload["x"] = x
            payload["y"] = y
        }
        send(payload)
    }

    func sendDown(button: Int) {
        send(["t": "down", "b": button])
    }

    func sendUp(button: Int) {
        send(["t": "up", "b": button])
    }

    func sendMoveRel(dx: Double, dy: Double) {
        let dxInt = Int(dx.rounded())
        let dyInt = Int(dy.rounded())
        if dxInt == 0 && dyInt == 0 { return }
        send(["t": "moverel", "dx": dxInt, "dy": dyInt])
    }

    func sendScroll(notches: Double) {
        scrollAccumulator += notches * scrollSpeed
        let whole = Int(scrollAccumulator.rounded(.towardZero))
        if whole == 0 { return }
        scrollAccumulator -= Double(whole)
        send(["t": "scroll", "d": max(-50, min(50, whole))])
    }

    func sendKeyTap(_ vk: Int) {
        send(["t": "key", "vk": vk])
    }

    func sendKeyDown(_ vk: Int) {
        send(["t": "keydown", "vk": vk])
    }

    func sendKeyUp(_ vk: Int) {
        send(["t": "keyup", "vk": vk])
    }

    func sendText(_ text: String) {
        guard !text.isEmpty else { return }
        send(["t": "type", "text": text])
    }

    /// Power and media actions understood by the PC agent (/command).
    func sendCommand(_ action: String) {
        guard let url = endpoint("command") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 6
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["action": action])
        session.dataTask(with: request).resume()
    }
}
