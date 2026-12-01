import Foundation

struct AgentStatus: Decodable {
    let ok: Bool
    let host: String?
    let platform: String?
    let agentVersion: String?
    let volume: Int?
    let muted: Bool?
}

/// One of the PC's open windows, as listed by the agent's window helper.
struct PCWindow: Decodable, Identifiable {
    let hwnd: Int64
    let pid: Int?
    let minimized: Bool?
    let state: String?
    let process: String
    let title: String

    var id: Int64 { hwnd }
}

private struct WindowListReply: Decodable {
    let ok: Bool
    let windows: [PCWindow]
}

/// A shortcut in the PC's real Desktop folders. `id` is an opaque hash; the
/// phone never receives the shortcut's path.
struct DesktopShortcut: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let iconVersion: String?
}

struct DesktopAppsSnapshot {
    let revision: String
    let apps: [DesktopShortcut]
}

private struct DesktopAppsReply: Decodable {
    let ok: Bool
    let revision: String?
    let apps: [DesktopShortcut]
    let error: String?
}

struct AgentReply: Decodable {
    let ok: Bool
    let result: String?
    let error: String?
}

private struct InputReply: Decodable {
    let ok: Bool
    let error: String?
}

enum AgentError: LocalizedError {
    case notConfigured
    case badAddress
    case http(Int, String?)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Add your PC's address and pairing token in Settings."
        case .badAddress:
            return "That address doesn't look valid."
        case let .http(code, message):
            if code == 401 { return "The pairing token was rejected." }
            return message ?? "The agent replied with HTTP \(code)."
        case let .transport(message):
            return message
        }
    }
}

/// Minimal HTTP client for the agent running on the PC.
struct AgentClient {
    var host: String
    var port: Int
    var token: String

    var isConfigured: Bool {
        baseURL != nil && !token.isEmpty
    }

    private var baseURL: URL? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, port > 0, port < 65_536 else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = trimmed
        components.port = port
        return components.url
    }

    func status() async throws -> AgentStatus {
        let data = try await call(path: "status", method: "GET", body: nil)
        return try JSONDecoder().decode(AgentStatus.self, from: data)
    }

    @discardableResult
    func send(_ action: String, value: String? = nil) async throws -> AgentReply {
        var payload: [String: Any] = ["action": action]
        if let value { payload["value"] = value }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await call(path: "command", method: "POST", body: body)
        let reply = try JSONDecoder().decode(AgentReply.self, from: data)
        if reply.ok == false {
            throw AgentError.transport(reply.error ?? "The PC rejected that command.")
        }
        return reply
    }

    /// The PC's open windows, front-most first.
    func windows() async throws -> [PCWindow] {
        let data = try await call(path: "windows", method: "GET", body: nil, timeout: 10)
        return try JSONDecoder().decode(WindowListReply.self, from: data).windows
    }

    /// Raises one window on the PC, restoring it if it was minimised.
    func activate(hwnd: Int64) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["hwnd": hwnd])
        _ = try await call(path: "windows/activate", method: "POST", body: body, timeout: 10)
    }

    /// The current shortcut inventory, with the redacted title/icon contract.
    func desktopApps() async throws -> DesktopAppsSnapshot {
        let data = try await call(path: "desktop/apps", method: "GET", body: nil, timeout: 20)
        let reply = try JSONDecoder().decode(DesktopAppsReply.self, from: data)
        guard reply.ok else {
            throw AgentError.transport(reply.error ?? "The PC could not read its desktop.")
        }
        return DesktopAppsSnapshot(revision: reply.revision ?? "", apps: reply.apps)
    }

    func desktopIcon(id: String) async throws -> Data {
        try await call(path: "desktop/apps/\(id)/icon", method: "GET", body: nil, timeout: 15)
    }

    @discardableResult
    func launchDesktopApp(id: String) async throws -> AgentReply {
        let body = try JSONSerialization.data(withJSONObject: ["id": id])
        let data = try await call(path: "desktop/apps/launch", method: "POST", body: body, timeout: 20)
        let reply = try JSONDecoder().decode(AgentReply.self, from: data)
        if reply.ok == false {
            throw AgentError.transport(reply.error ?? "The PC could not open that shortcut.")
        }
        return reply
    }

    @discardableResult
    func windowAction(hwnd: Int64, action: WindowAction) async throws -> AgentReply {
        let body = try JSONSerialization.data(withJSONObject: ["hwnd": hwnd, "action": action.rawValue])
        let data = try await call(path: "windows/action", method: "POST", body: body, timeout: 10)
        let reply = try JSONDecoder().decode(AgentReply.self, from: data)
        if reply.ok == false {
            throw AgentError.transport(reply.error ?? "The PC could not change that window.")
        }
        return reply
    }

    /// One input helper event: move/down/up/click/scroll/key/type.
    func input(_ payload: [String: Any]) async throws {
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await call(path: "input", method: "POST", body: body, timeout: 8)
        let reply = try JSONDecoder().decode(InputReply.self, from: data)
        if reply.ok == false {
            throw AgentError.transport(reply.error ?? "The PC rejected that input.")
        }
    }

    private func call(
        path: String,
        method: String,
        body: Data?,
        timeout: TimeInterval = 6
    ) async throws -> Data {
        guard let baseURL else { throw AgentError.badAddress }
        guard !token.isEmpty else { throw AgentError.notConfigured }

        var url = baseURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue(token, forHTTPHeaderField: "X-Agent-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AgentError.transport("Unexpected response from the agent.")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw AgentError.http(http.statusCode, Self.serverMessage(data))
            }
            return data
        } catch let error as AgentError {
            throw error
        } catch {
            throw AgentError.transport(error.localizedDescription)
        }
    }

    private static func serverMessage(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let message = object["error"] as? String,
           !message.isEmpty {
            return message
        }
        return text
    }
}
