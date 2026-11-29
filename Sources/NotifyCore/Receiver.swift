import Foundation
import Network

public final class HookReceiver: @unchecked Sendable {

    public struct Config: Sendable {
        public var host: String
        public var port: UInt16
        public var token: String
        public var interactive: Bool
        public var decisionTimeout: TimeInterval
        public var readTimeout: TimeInterval

        public init(
            host: String = "127.0.0.1",
            port: UInt16 = 47600,
            token: String,
            interactive: Bool = true,
            decisionTimeout: TimeInterval = 600,
            readTimeout: TimeInterval = 15
        ) {
            self.host = host
            self.port = port
            self.token = token
            self.interactive = interactive
            self.decisionTimeout = decisionTimeout
            self.readTimeout = readTimeout
        }
    }

    public enum StartError: Error, Equatable {
        case nonLoopbackHost
        case invalidPort
        case portInUse
        case listenerFailed(String)
    }

    public enum Status: Sendable, Equatable {
        case stopped
        case listening(port: UInt16)
        /// The port is taken. Typed, so the app can retry without matching on a
        /// human readable message.
        case portBusy(port: UInt16)
        case failed(String)
    }

    public let broker = DecisionBroker()
    public var onPayload: (@Sendable (HookPayload, UUID) -> Void)?
    public var onStatusChange: (@Sendable (Status) -> Void)?

    private let config: Config
    private let queue = DispatchQueue(label: "claudius-island.receiver")
    private var listener: NWListener?
    /// Written from the listener's state handler on the network queue and from
    /// start and stop on the main thread, read from both. A lock keeps the enum
    /// payload (a port or a message string) from being read while it is replaced.
    private let statusLock = NSLock()
    private var storedStatus: Status = .stopped
    private let log: (String) -> Void

    public init(config: Config, log: @escaping (String) -> Void = { _ in }) {
        self.config = config
        self.log = log
    }

    public func currentStatus() -> Status {
        statusLock.lock()
        defer { statusLock.unlock() }
        return storedStatus
    }

    public func start() throws {
        guard config.host == "127.0.0.1" || config.host == "localhost" || config.host == "::1" else {
            throw StartError.nonLoopbackHost
        }
        guard config.port > 0 else { throw StartError.invalidPort }
        guard let port = NWEndpoint.Port(rawValue: config.port) else {
            throw StartError.invalidPort
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)

        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            throw StartError.listenerFailed(String(describing: error))
        }

        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.update(.listening(port: self.config.port))
                self.log("listening on 127.0.0.1:\(self.config.port)")
            case .failed(let error):
                let text = String(describing: error)
                if text.contains("48") || text.lowercased().contains("address already in use") {
                    self.update(.portBusy(port: self.config.port))
                } else {
                    self.update(.failed(text))
                }
                listener?.cancel()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        update(.stopped)
        Task { await broker.dismissAll() }
    }

    private func update(_ newStatus: Status) {
        statusLock.lock()
        storedStatus = newStatus
        statusLock.unlock()
        onStatusChange?(newStatus)
    }

    private func accept(_ connection: NWConnection) {
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .ready:
                self.scheduleReadTimeout(connection)
                self.read(connection, buffer: Data())
            case .failed, .cancelled:
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func scheduleReadTimeout(_ connection: NWConnection) {
        queue.asyncAfter(deadline: .now() + config.readTimeout) { [weak self, weak connection] in
            guard self != nil, let connection else { return }
            connection.cancel()
        }
    }

    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                connection.cancel()
                return
            }
            var buffer = buffer
            if let data { buffer.append(data) }

            do {
                let request = try HTTPParser.parse(buffer)
                self.handle(connection, request: request)
            } catch HTTPParseError.incomplete {
                if isComplete {
                    connection.cancel()
                } else if buffer.count > HTTPParser.maxHeaderBytes + HTTPParser.maxBodyBytes {
                    self.respond(connection, .empty(413, "Payload Too Large"))
                } else {
                    self.read(connection, buffer: buffer)
                }
            } catch HTTPParseError.bodyTooLarge {
                self.respond(connection, .empty(413, "Payload Too Large"))
            } catch {
                self.respond(connection, .empty(400, "Bad Request"))
            }
        }
    }

    private func handle(_ connection: NWConnection, request: HTTPRequest) {
        guard TokenAuth.matches(request.header("authorization"), token: config.token) else {
            respond(connection, .empty(401, "Unauthorized"))
            return
        }
        guard request.path == "/event" else {
            respond(connection, .empty(404, "Not Found"))
            return
        }
        guard request.method == "POST" else {
            respond(connection, .empty(405, "Method Not Allowed"))
            return
        }
        guard !request.body.isEmpty else {
            respond(connection, .empty(400, "Bad Request"))
            return
        }

        let payload: HookPayload
        do {
            payload = try HookPayload.decode(request.body)
        } catch {
            respond(connection, .empty(400, "Bad Request"))
            return
        }

        let id = UUID()
        let category = CategoryMap.category(for: payload)

        if config.interactive && category == .permissionRequest {
            Task {
                await broker.register(.init(id: id, payload: payload, dedupeKey: DedupeWindow.key(sessionId: payload.sessionId, toolName: payload.toolName)))
                onPayload?(payload, id)
                let decision = await broker.waitForDecision(id: id, timeout: config.decisionTimeout)
                if let decision {
                    respond(connection, .json(200, "OK", body: decision.responseJSON()))
                } else {
                    respond(connection, .empty(204, "No Content"))
                }
            }
            return
        }

        respond(connection, .empty(204, "No Content"))
        onPayload?(payload, id)
    }

    private func respond(_ connection: NWConnection, _ response: HTTPResponse) {
        let data = response.serialized()
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
