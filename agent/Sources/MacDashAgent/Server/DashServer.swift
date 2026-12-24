// WebSocket server (Network.framework) that the phone panel connects to.
//
// - Listens on TCP 8765 and advertises "_macdash._tcp" over Bonjour.
// - Loopback connections (USB via `adb reverse`) are trusted immediately.
// - Any other connection (Wi-Fi) must send {"type":"auth","token":…} first.
// - While at least one client is authenticated, stats are pushed every second
//   (every 5 s while the Mac is locked or its displays sleep).
//
// All mutable state lives on one serial queue, so no locks are needed. Swift
// can't see that confinement, hence @unchecked Sendable on DashServer and
// Client: every method that touches state runs on `queue` (Network.framework
// calls its handlers there, and public entry points hop onto it).

import Foundation
import Network
import ProcessKit

nonisolated struct ClientSummary: Identifiable, Equatable, Sendable {
    enum Link: Sendable { case usb, wifi, encryptedWiFi }

    let id: ObjectIdentifier
    /// The phone's name, or its address until it says it (panels before 0.8.0 never do).
    let label: String
    let link: Link
    let since: Date
}

nonisolated final class DashServer: @unchecked Sendable {
    static let bonjourType = "_macdash._tcp"
    /// The app's version; the number here only serves `swift run` and tests.
    static let agentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.9.0"
    /// How long to wait before listening again after a failure (another copy held the port…).
    private static let listenRetryDelay: TimeInterval = 5
    /// Messages a slow phone may have waiting before it's skipped, and how long before it's dropped.
    private static let maxBacklog = 5
    private static let backlogTimeout: TimeInterval = 30
    /// One stats message in this many seconds while nobody can see the Mac's screen.
    private static let awayInterval = 5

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
    private let tlsPort: UInt16
    private let tlsIdentity: TLSIdentity?
    private let pairingToken: String
    private let queue = DispatchQueue(label: "macdash.server")
    private let metrics = MetricsCollector()
    /// Where the main-actor Now Playing monitor drops its answers.
    var nowPlayingBox: NowPlayingBox { metrics.nowPlaying }
    var claudeBox: ClaudeBox { metrics.claude }
    var geminiBox: GeminiBox { metrics.gemini }
    var tasksBox: TasksBox { metrics.tasks }
    private let actionStore: ActionStore
    private let actionRunner = ActionRunner()

    private var listener: NWListener?
    private var tlsListener: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]
    private var statsTimer: DispatchSourceTimer?
    private var ticksSinceStats = 0
    private var wasAway = false
    private var isStopped = false
    /// Processes shown on a phone's detail view, and their paths: only these can be quit from there.
    private var shownProcesses: [pid_t: String] = [:]
    /// Tasks the phone completed, and when: only these can be reopened (Undo), for 10 minutes.
    private var completedFromPhone: [String: Date] = [:]

    private final class Client: @unchecked Sendable {
        let connection: NWConnection
        let isLoopback: Bool
        let isEncrypted: Bool
        let since = Date()
        var isAuthenticated: Bool
        /// Given by the phone after hello.
        var name: String?
        /// Messages handed to the network and not sent yet, and when one last went out.
        var backlog = 0
        var lastSent = Date()
        var isReadingDetails = false

        init(connection: NWConnection, isLoopback: Bool, isEncrypted: Bool) {
            self.connection = connection
            self.isLoopback = isLoopback
            self.isEncrypted = isEncrypted
            self.isAuthenticated = isLoopback
        }

        var link: ClientSummary.Link { isLoopback ? .usb : isEncrypted ? .encryptedWiFi : .wifi }

        var label: String {
            if let name { return name }
            if isLoopback { return "USB" }
            if case let .hostPort(host, _) = connection.endpoint { return "\(host)" }
            return "\(connection.endpoint)"
        }
    }

    init(port: UInt16 = AgentEnvironment.port, tlsPort: UInt16 = AgentEnvironment.tlsPort,
         tlsIdentity: TLSIdentity? = nil, pairingToken: String, actionStore: ActionStore,
         onListeningChanged: @escaping ListeningHandler, onClientsChanged: @escaping ClientsHandler,
         onActionsReordered: @escaping ActionsHandler) {
        self.port = port
        self.tlsPort = tlsPort
        self.tlsIdentity = tlsIdentity
        self.pairingToken = pairingToken
        self.actionStore = actionStore
        self.onListeningChanged = onListeningChanged
        self.onClientsChanged = onClientsChanged
        self.onActionsReordered = onActionsReordered
    }

    // MARK: - Lifecycle

    func start() {
        queue.async { [self] in
            isStopped = false
            listen()
            listenSecurely()
        }
    }

    private func listen() {
        do {
            let parameters = NWParameters.tcp
            let listener = try makeListener(parameters, port: port, encrypted: false)
            listener.service = NWListener.Service(name: Host.current().localizedName, type: Self.bonjourType)
            listener.stateUpdateHandler = { [weak self] state in self?.listenerStateChanged(state) }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            notifyListening(false, error: error.localizedDescription)
            retryListening { $0.listen() }
        }
    }

    /// The encrypted port. Its trouble never takes the plain one down.
    private func listenSecurely() {
        guard let tlsIdentity, let secIdentity = sec_identity_create(tlsIdentity.identity) else { return }
        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)
        sec_protocol_options_set_min_tls_protocol_version(tlsOptions.securityProtocolOptions, .TLSv12)
        guard let listener = try? makeListener(NWParameters(tls: tlsOptions), port: tlsPort, encrypted: true) else {
            retryListening { $0.listenSecurely() }
            return
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed = state, let self else { return }
            self.tlsListener?.cancel()
            self.tlsListener = nil
            self.retryListening { $0.listenSecurely() }
        }
        listener.start(queue: queue)
        tlsListener = listener
    }

    private func makeListener(_ parameters: NWParameters, port: UInt16, encrypted: Bool) throws -> NWListener {
        let webSocketOptions = NWProtocolWebSocket.Options()
        webSocketOptions.autoReplyPing = true
        parameters.allowLocalEndpointReuse = true
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocketOptions, at: 0)
        guard let endpoint = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EINVAL) }
        let listener = try NWListener(using: parameters, on: endpoint)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection, encrypted: encrypted) }
        return listener
    }

    private func retryListening(_ listen: @escaping @Sendable (DashServer) -> Void) {
        queue.asyncAfter(deadline: .now() + Self.listenRetryDelay) { [weak self] in
            guard let self, !self.isStopped else { return }
            listen(self)
        }
    }

    func stop() {
        queue.async { [self] in
            isStopped = true
            stopStatsTimer()
            clients.values.forEach { $0.connection.cancel() }
            clients.removeAll()
            listener?.cancel()
            listener = nil
            tlsListener?.cancel()
            tlsListener = nil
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
            // Its "cancelled" would clear the error just shown.
            listener?.stateUpdateHandler = nil
            listener?.cancel()
            listener = nil
            retryListening { $0.listen() }
        case .cancelled:
            notifyListening(false, error: nil)
        default:
            break
        }
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection, encrypted: Bool) {
        let client = Client(connection: connection, isLoopback: Self.isLoopback(connection.endpoint),
                            isEncrypted: encrypted)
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

        case "focusSession":
            guard client.isAuthenticated else { return }
            let resultID = "session:" + (message.id ?? "")
            let sessionTitle: String? = message.id.flatMap { id in
                metrics.claude.value?.sessions.first(where: { $0.id == id })?.title
                    ?? metrics.gemini.value?.sessions.first(where: { $0.id == id })?.title
            }
            guard let title = sessionTitle else {
                send(ActionResultMessage(id: resultID, ok: false, message: "That session is gone"), to: client)
                return
            }
            Task { @MainActor [weak self] in
                let outcome = SessionFocus.focus(title: title)
                guard let self else { return }
                self.queue.async {
                    self.send(ActionResultMessage(id: resultID, ok: outcome.ok, message: outcome.message), to: client)
                }
            }

        case "panel":
            guard client.isAuthenticated, let name = message.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return }
            client.name = String(name.prefix(60))
            clientsDidChange()

        case "details":
            guard client.isAuthenticated else { return }
            sendDetails(message.name, to: client)

        case "quitProcess":
            guard client.isAuthenticated else { return }
            quitProcess(message.id ?? "", from: client)

        case "completeTask", "reopenTask":
            guard client.isAuthenticated else { return }
            handleTask(message, from: client)

        case "control":
            guard client.isAuthenticated else { return }
            let resultID = "control:" + (message.name ?? "")
            metrics.controls.apply(message, runner: actionRunner) { [weak self] outcome in
                // Success shows in the next stats; only a failure needs words.
                guard !outcome.ok, let self else { return }
                self.queue.async {
                    self.send(ActionResultMessage(id: resultID, ok: false, message: outcome.message), to: client)
                }
            }

        default:
            send(ErrorMessage(message: "Unknown message type: \(message.type)"), to: client)
        }
    }

    // MARK: - Details

    /// The last hour of one metric and its heaviest processes. One at a time per phone: `top` takes a second.
    private func sendDetails(_ name: String?, to client: Client) {
        guard let metric = name.flatMap(DetailMetric.init) else {
            send(ErrorMessage(message: "Unknown metric: \(name ?? "")"), to: client)
            return
        }
        guard !client.isReadingDetails else { return }
        client.isReadingDetails = true
        Task { [weak self] in
            let processes = await TopProcesses.read(metric)
            let paths = (processes ?? []).filter(\.canQuit).map { ($0.id, ProcessList.path(of: $0.id)) }
            guard let self else { return }
            self.queue.async {
                client.isReadingDetails = false
                for (pid, path) in paths { self.shownProcesses[pid] = path }
                let (times, series) = self.metrics.history.series(metric)
                self.send(DetailsMessage(metric: metric.rawValue, times: times, series: series,
                                         processes: processes), to: client)
            }
        }
    }

    private func quitProcess(_ id: String, from client: Client) {
        let outcome: ActionOutcome
        if let pid = pid_t(id), let path = shownProcesses[pid] {
            outcome = TopProcesses.quit(pid: pid, path: path)
        } else {
            outcome = .failure("That process is gone")
        }
        send(ActionResultMessage(id: "quit:" + id, ok: outcome.ok, message: outcome.message), to: client)
    }

    // MARK: - Tasks

    /// The phone may complete a task it was shown (Today or Inbox), and reopen one
    /// it completed in the last 10 minutes: never any other task.
    private func handleTask(_ message: IncomingEnvelope, from client: Client) {
        let id = message.id ?? ""
        let resultID = "task:" + id
        let completing = message.type == "completeTask"
        completedFromPhone = completedFromPhone.filter { Date().timeIntervalSince($0.value) < 600 }
        let shown = metrics.tasks.value.map { ($0.today + $0.inbox).contains { $0.id == id } } ?? false
        guard completing ? shown : completedFromPhone[id] != nil else {
            send(ActionResultMessage(id: resultID, ok: false, message: "That task is gone"), to: client)
            return
        }
        let box = metrics.tasks
        Task { [weak self] in
            let outcome = completing ? await SlipwayCLI.complete(id) : await SlipwayCLI.reopen(id)
            // Read the lists again at once, so every phone sees the change now.
            if outcome.ok { box.set(await SlipwayCLI.readLists()) }
            guard let self else { return }
            self.queue.async {
                if outcome.ok {
                    if completing { self.completedFromPhone[id] = Date() } else { self.completedFromPhone[id] = nil }
                }
                self.send(ActionResultMessage(id: resultID, ok: outcome.ok, message: outcome.message), to: client)
            }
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
        client.backlog += 1
        // Called on `queue`, like every handler of the connection.
        client.connection.send(content: data, contentContext: context, isComplete: true,
                               completion: .contentProcessed { _ in
            client.backlog -= 1
            client.lastSent = Date()
            completion?()
        })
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
        // A phone that just connected gets its first stats at the next tick, even while away.
        ticksSinceStats = Self.awayInterval
        if authenticated.isEmpty { stopStatsTimer() } else { startStatsTimerIfNeeded() }

        let summaries = authenticated.map {
            ClientSummary(id: ObjectIdentifier($0), label: $0.label, link: $0.link, since: $0.since)
        }.sorted { $0.since < $1.since }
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
        // While nobody can see the Mac, the phone shows a dim clock: one message in five is enough.
        // Presence itself is read every second, so unlocking the Mac wakes the phone at once.
        let presence = PresenceSampler.sample()
        ticksSinceStats += 1
        if presence.isAway, wasAway, ticksSinceStats < Self.awayInterval { return }
        wasAway = presence.isAway
        ticksSinceStats = 0

        // Encode once, send the same bytes to every phone.
        guard let data = MessageCoder.encode(metrics.collect(presence: presence)) else { return }
        for (key, client) in clients where client.isAuthenticated {
            guard client.backlog < Self.maxBacklog else {
                // Asleep or out of range: old stats are worth nothing, so none pile up.
                if Date().timeIntervalSince(client.lastSent) > Self.backlogTimeout { drop(key) }
                continue
            }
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
