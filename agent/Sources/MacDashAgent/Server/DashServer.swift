// WebSocket server (Network.framework) that the phone panel connects to.
//
// - Listens on TCP 8765 and advertises "_macdash._tcp" over Bonjour.
// - Loopback connections (USB via `adb reverse`) are trusted immediately.
// - Any other connection (Wi-Fi) must send {"type":"auth","token":…} first.
// - While at least one client is authenticated, stats are pushed every second.
//
// All mutable state lives on one serial queue, so no locks are needed. Swift
// can't see that confinement, hence @unchecked Sendable on DashServer and
// Client: every method that touches state runs on `queue` (Network.framework
// calls its handlers there, and public entry points hop onto it).

import Foundation
import Network

nonisolated struct ClientSummary: Identifiable, Equatable, Sendable {
    let id: ObjectIdentifier
    let label: String
    let isUSB: Bool
}

nonisolated final class DashServer: @unchecked Sendable {
    static let defaultPort: UInt16 = 8765
    static let bonjourType = "_macdash._tcp"
    static let agentVersion = "0.4.0"

    typealias ListeningHandler = @MainActor @Sendable (_ listening: Bool, _ error: String?) -> Void
    typealias ClientsHandler = @MainActor @Sendable ([ClientSummary]) -> Void
    typealias ActionsHandler = @MainActor @Sendable ([DashAction]) -> Void

    /// Called on the main actor whenever something the menu bar shows changes.
    /// Set once at init, so the queue never reads a value the UI is writing.
    private let onListeningChanged: ListeningHandler
    private let onClientsChanged: ClientsHandler
    /// A phone reordered the buttons.
    private let onActionsReordered: ActionsHandler

    private let port: UInt16
    private let pairingToken: String
    private let queue = DispatchQueue(label: "macdash.server")
    private let metrics = MetricsCollector()
    /// Where the main-actor Now Playing monitor drops its answers.
    var nowPlayingBox: NowPlayingBox { metrics.nowPlaying }
    var claudeBox: ClaudeBox { metrics.claude }
    private let actionStore: ActionStore
    private let actionRunner = ActionRunner()

    private var listener: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]
    private var statsTimer: DispatchSourceTimer?

    private final class Client: @unchecked Sendable {
        let connection: NWConnection
        let isLoopback: Bool
        var isAuthenticated: Bool

        init(connection: NWConnection, isLoopback: Bool) {
            self.connection = connection
            self.isLoopback = isLoopback
            self.isAuthenticated = isLoopback
        }

        var label: String {
            if case let .hostPort(host, _) = connection.endpoint { return "\(host)" }
            return "\(connection.endpoint)"
        }
    }

    init(port: UInt16 = DashServer.defaultPort, pairingToken: String, actionStore: ActionStore,
         onListeningChanged: @escaping ListeningHandler, onClientsChanged: @escaping ClientsHandler,
         onActionsReordered: @escaping ActionsHandler) {
        self.port = port
        self.pairingToken = pairingToken
        self.actionStore = actionStore
        self.onListeningChanged = onListeningChanged
        self.onClientsChanged = onClientsChanged
        self.onActionsReordered = onActionsReordered
    }

    // MARK: - Lifecycle

    func start() {
        queue.async { [self] in
            do {
                let webSocketOptions = NWProtocolWebSocket.Options()
                webSocketOptions.autoReplyPing = true

                let parameters = NWParameters.tcp
                parameters.allowLocalEndpointReuse = true
                parameters.defaultProtocolStack.applicationProtocols.insert(webSocketOptions, at: 0)

                guard let listenPort = NWEndpoint.Port(rawValue: port) else { return }
                let listener = try NWListener(using: parameters, on: listenPort)
                listener.service = NWListener.Service(name: Host.current().localizedName,
                                                      type: Self.bonjourType)
                listener.stateUpdateHandler = { [weak self] state in self?.listenerStateChanged(state) }
                listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                listener.start(queue: queue)
                self.listener = listener
            } catch {
                notifyListening(false, error: error.localizedDescription)
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopStatsTimer()
            clients.values.forEach { $0.connection.cancel() }
            clients.removeAll()
            listener?.cancel()
            listener = nil
        }
    }

    /// Re-reads actions.json and sends the new button list to every phone.
    func reloadActions(completion: @escaping @MainActor @Sendable (String?) -> Void) {
        queue.async { [self] in
            let error = actionStore.reload()
            broadcastHello()
            Task { @MainActor in completion(error) }
        }
    }

    /// Saves the list from the Actions window and sends it to every phone.
    func saveActions(_ actions: [DashAction], completion: @escaping @MainActor @Sendable (String?) -> Void) {
        queue.async { [self] in
            let error = actionStore.save(actions)
            broadcastHello()
            Task { @MainActor in completion(error) }
        }
    }

    /// Runs an action from the Actions window, the same way a phone would.
    func run(_ action: DashAction, completion: @escaping @MainActor @Sendable (ActionOutcome) -> Void) {
        actionRunner.run(action) { outcome in
            Task { @MainActor in completion(outcome) }
        }
    }

    private func broadcastHello() {
        for client in clients.values where client.isAuthenticated {
            sendHello(to: client)
        }
    }

    private func listenerStateChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            notifyListening(true, error: nil)
        case .failed(let error):
            notifyListening(false, error: error.localizedDescription)
            listener?.cancel()
        case .cancelled:
            notifyListening(false, error: nil)
        default:
            break
        }
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        let client = Client(connection: connection, isLoopback: Self.isLoopback(connection.endpoint))
        let key = ObjectIdentifier(client)
        clients[key] = client

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if client.isAuthenticated {
                    self.sendHello(to: client)
                    self.clientsDidChange()
                } else {
                    // Give Wi-Fi clients 10 seconds to authenticate.
                    self.queue.asyncAfter(deadline: .now() + 10) { [weak self] in
                        guard let self, let pending = self.clients[key], !pending.isAuthenticated else { return }
                        self.sendErrorAndDrop("Pairing token required", key: key)
                    }
                }
            case .failed, .cancelled:
                self.drop(key)
            default:
                break
            }
        }
        receiveNext(from: client, key: key)
        connection.start(queue: queue)
    }

    private func drop(_ key: ObjectIdentifier) {
        guard let client = clients.removeValue(forKey: key) else { return }
        client.connection.cancel()
        clientsDidChange()
    }

    private func receiveNext(from client: Client, key: ObjectIdentifier) {
        client.connection.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            if error != nil {
                self.drop(key)
                return
            }
            if let data, !data.isEmpty, Self.isTextFrame(context) {
                self.handleMessage(data, from: client, key: key)
            }
            // Keep reading as long as the client is still connected.
            if self.clients[key] != nil {
                self.receiveNext(from: client, key: key)
            }
        }
    }

    private func handleMessage(_ data: Data, from client: Client, key: ObjectIdentifier) {
        guard let message = MessageCoder.decodeIncoming(data) else {
            send(ErrorMessage(message: "Malformed message"), to: client)
            return
        }

        switch message.type {
        case "auth":
            guard message.token == pairingToken else {
                sendErrorAndDrop("Wrong pairing token", key: key)
                return
            }
            if !client.isAuthenticated {
                client.isAuthenticated = true
                sendHello(to: client)
                clientsDidChange()
            }

        case "runAction":
            guard client.isAuthenticated else { return }
            guard let actionID = message.id, let action = actionStore.action(withID: actionID) else {
                send(ActionResultMessage(id: message.id ?? "", ok: false, message: "Unknown action"), to: client)
                return
            }
            actionRunner.run(action) { [weak self] outcome in
                guard let self else { return }
                self.queue.async {
                    self.send(ActionResultMessage(id: actionID, ok: outcome.ok, message: outcome.message),
                              to: client)
                }
            }

        case "reorderActions":
            guard client.isAuthenticated else { return }
            guard let ids = message.ids, let list = actionStore.reorder(ids) else {
                // Out of date (the Mac changed the list meanwhile): put the phone back in step.
                send(ErrorMessage(message: "Couldn't move the button"), to: client)
                sendHello(to: client)
                return
            }
            broadcastHello()
            let handler = onActionsReordered
            Task { @MainActor in handler(list) }

        default:
            send(ErrorMessage(message: "Unknown message type: \(message.type)"), to: client)
        }
    }

    // MARK: - Sending
    // Text sent to the phone stays English, as PROTOCOL.md says: the panel shows
    // the messages it knows in the phone's language, not the Mac's.

    private func sendHello(to client: Client) {
        let hello = HelloMessage(protocolVersion: protocolVersion,
                                 hostName: Host.current().localizedName ?? "Mac",
                                 agentVersion: Self.agentVersion,
                                 actions: actionStore.actions.map(\.info))
        send(hello, to: client)
    }

    private func send<T: Encodable>(_ message: T, to client: Client, then completion: (@Sendable () -> Void)? = nil) {
        guard let data = MessageCoder.encode(message) else { completion?(); return }
        send(data, to: client, then: completion)
    }

    private func send(_ data: Data, to client: Client, then completion: (@Sendable () -> Void)? = nil) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "text", metadata: [metadata])
        client.connection.send(content: data, contentContext: context, isComplete: true,
                               completion: .contentProcessed { _ in completion?() })
    }

    /// Sends an error, and only closes once it has gone out: cancelling right
    /// away would discard the frame and the phone would never see why.
    /// The client stops counting as connected immediately.
    private func sendErrorAndDrop(_ message: String, key: ObjectIdentifier) {
        guard let client = clients.removeValue(forKey: key) else { return }
        clientsDidChange()
        send(ErrorMessage(message: message), to: client) {
            client.connection.cancel()
        }
    }

    // MARK: - Stats loop

    private func clientsDidChange() {
        let authenticated = clients.values.filter(\.isAuthenticated)
        if authenticated.isEmpty { stopStatsTimer() } else { startStatsTimerIfNeeded() }

        let summaries = authenticated.map {
            ClientSummary(id: ObjectIdentifier($0), label: $0.isLoopback ? "USB" : $0.label, isUSB: $0.isLoopback)
        }
        let handler = onClientsChanged
        Task { @MainActor in handler(summaries) }
    }

    private func startStatsTimerIfNeeded() {
        guard statsTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(1), leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.broadcastStats() }
        timer.resume()
        statsTimer = timer
    }

    private func stopStatsTimer() {
        statsTimer?.cancel()
        statsTimer = nil
    }

    private func broadcastStats() {
        // Encode once, send the same bytes to every phone.
        guard let data = MessageCoder.encode(metrics.collect()) else { return }
        for client in clients.values where client.isAuthenticated {
            send(data, to: client)
        }
    }

    // MARK: - Helpers

    private func notifyListening(_ listening: Bool, error: String?) {
        let handler = onListeningChanged
        Task { @MainActor in handler(listening, error) }
    }

    private static func isTextFrame(_ context: NWConnection.ContentContext?) -> Bool {
        guard let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                as? NWProtocolWebSocket.Metadata else { return false }
        return metadata.opcode == .text
    }

    private static func isLoopback(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let address): return address.isLoopback
        case .ipv6(let address): return address.isLoopback || address.asIPv4?.isLoopback == true
        case .name(let name, _): return name == "localhost"
        @unknown default: return false
        }
    }
}
