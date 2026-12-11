import Foundation
import Network

enum AMIError: Error, LocalizedError {
    case badPort
    case timeout
    case connection(String)
    case rejected(String)
    case missingSecret
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .badPort: return "The AMI port isn't valid."
        case .timeout: return "The PBX didn't answer in time. Check the host, port 5038, and the AMI permit list."
        case .connection(let detail): return "Couldn't connect to the PBX: \(detail)"
        case .rejected(let message): return "The PBX refused the request: \(message)"
        case .missingSecret: return "Enter the AMI secret in Settings first."
        case .notConfigured: return "Enter the PBX host and ring channel in Settings first."
        }
    }
}

/// One short AMI session: connect, log in, run one action (or none), log off.
final class AMIClient {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "net.rjtechnologies.clicktodial.ami")
    private var buffer = Data()
    private var finished = false
    private var completion: ((Result<String, Error>) -> Void)?
    private var timeoutItem: DispatchWorkItem?

    private static let crlf = Data("\r\n".utf8)
    private static let messageEnd = Data("\r\n\r\n".utf8)

    init(host: String, port: Int) throws {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0, port <= 65535 else {
            throw AMIError.badPort
        }
        connection = NWConnection(host: NWEndpoint.Host(host), port: p, using: .tcp)
    }

    /// Logs in and out without doing anything else. Use for Test Connection.
    func testLogin(username: String, secret: String, completion: @escaping (Result<String, Error>) -> Void) {
        run(username: username, secret: secret, action: nil, completion: completion)
    }

    /// Rings `channel`; when it answers, dials `exten` in `context`.
    func originate(channel: String, context: String, exten: String, callerIDName: String,
                   extensionNumber: String, username: String, secret: String,
                   completion: @escaping (Result<String, Error>) -> Void) {
        let actionID = "c2d-\(UUID().uuidString.prefix(8))"
        let name = Normalizer.amiSafe(callerIDName)
        let shown = name.isEmpty ? "Dialing" : name
        let lines = [
            "Action: Originate",
            "ActionID: \(actionID)",
            "Channel: \(channel)",
            "Context: \(context)",
            "Exten: \(exten)",
            "Priority: 1",
            // What the desk phone shows while it rings.
            "CallerID: \"\(shown)\" <\(exten)>",
            "Timeout: 30000",
            "Async: true",
            // FreePBX identifies the calling extension from these. Without them,
            // it would treat the dialed number as the caller.
            "Variable: REALCALLERIDNUM=\(extensionNumber)",
            "Variable: AMPUSER=\(extensionNumber)",
        ]
        run(username: username, secret: secret, action: lines, completion: completion)
    }

    // MARK: - Session

    private func run(username: String, secret: String, action: [String]?,
                     completion: @escaping (Result<String, Error>) -> Void) {
        self.completion = completion

        let timeout = DispatchWorkItem { [weak self] in self?.finish(.failure(AMIError.timeout)) }
        timeoutItem = timeout
        queue.asyncAfter(deadline: .now() + 10, execute: timeout)

        // Captures self strongly on purpose: the session keeps itself alive until
        // finish() clears this handler.
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                self.readBanner(username: username, secret: secret, action: action)
            case .failed(let error):
                self.finish(.failure(AMIError.connection(error.localizedDescription)))
            case .waiting(let error):
                self.finish(.failure(AMIError.connection(error.localizedDescription)))
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func readBanner(username: String, secret: String, action: [String]?) {
        // The PBX greets with one line, for example "Asterisk Call Manager/7.0.3".
        read(until: Self.crlf) { [weak self] _ in
            guard let self else { return }
            let login = [
                "Action: Login",
                "Username: \(Normalizer.amiSafe(username, maxLength: 80))",
                "Secret: \(secret.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: ""))",
                "Events: off",
            ]
            self.send(login) {
                self.readResponse { response in
                    guard response["Response"]?.lowercased() == "success" else {
                        self.finish(.failure(AMIError.rejected(response["Message"] ?? "Login failed")))
                        return
                    }
                    guard let action else {
                        self.logoffAndFinish(.success("Logged in to the PBX."))
                        return
                    }
                    self.send(action) {
                        self.readResponse { response in
                            if response["Response"]?.lowercased() == "success" {
                                self.logoffAndFinish(.success(response["Message"] ?? "Call queued."))
                            } else {
                                self.logoffAndFinish(.failure(AMIError.rejected(response["Message"] ?? "Originate failed")))
                            }
                        }
                    }
                }
            }
        }
    }

    /// Reads messages until one carries a Response header (skips any stray events).
    private func readResponse(_ handler: @escaping ([String: String]) -> Void) {
        read(until: Self.messageEnd) { [weak self] data in
            guard let self else { return }
            let fields = Self.parse(data)
            if fields["Response"] != nil {
                handler(fields)
            } else {
                self.readResponse(handler)
            }
        }
    }

    private func logoffAndFinish(_ result: Result<String, Error>) {
        send(["Action: Logoff"]) { [weak self] in self?.finish(result) }
    }

    // MARK: - I/O

    private func send(_ lines: [String], then next: @escaping () -> Void) {
        let text = lines.joined(separator: "\r\n") + "\r\n\r\n"
        connection.send(content: Data(text.utf8), completion: .contentProcessed { [weak self] error in
            if let error {
                self?.finish(.failure(AMIError.connection(error.localizedDescription)))
            } else {
                next()
            }
        })
    }

    private func read(until delimiter: Data, _ handler: @escaping (Data) -> Void) {
        if finished { return }
        if let range = buffer.range(of: delimiter) {
            let chunk = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            handler(chunk)
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.buffer.append(data) }
            if let error {
                self.finish(.failure(AMIError.connection(error.localizedDescription)))
            } else if isComplete && self.buffer.range(of: delimiter) == nil {
                self.finish(.failure(AMIError.connection("The PBX closed the connection.")))
            } else {
                self.read(until: delimiter, handler)
            }
        }
    }

    private static func parse(_ data: Data) -> [String: String] {
        var fields: [String: String] = [:]
        let text = String(decoding: data, as: UTF8.self)
        for line in text.components(separatedBy: "\r\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            fields[key] = value
        }
        return fields
    }

    private func finish(_ result: Result<String, Error>) {
        queue.async { [self] in
            guard !finished else { return }
            finished = true
            timeoutItem?.cancel()
            connection.stateUpdateHandler = nil
            connection.cancel()
            let done = completion
            completion = nil
            DispatchQueue.main.async { done?(result) }
        }
    }
}
