// Combines all samplers into one StatsMessage. Not thread-safe on purpose:
// it's only ever called from the server's serial queue.

import Foundation

nonisolated final class MetricsCollector {
    private let cpuSampler = CPUSampler()
    private let memorySampler = MemorySampler()
    private let gpuSampler = GPUSampler()
    private let networkSampler = NetworkSampler()
    private let diskSampler = DiskSampler()
    private let temperatureSampler = TemperatureSampler()
    private let powerSampler = PowerSampler()
    private let timeMachineSampler = TimeMachineSampler()
    /// Filled on the main actor by NowPlayingMonitor; read here.
    let nowPlaying = NowPlayingBox()
    /// Filled by ClaudeMonitor; read here.
    let claude = ClaudeBox()
    /// Filled by GeminiMonitor; read here.
    let gemini = GeminiBox()
    /// Filled by TasksMonitor and after the phone completes a task; read here.
    let tasks = TasksBox()
    /// Sound and power controls; the server applies the phone's changes through it.
    let controls = MacControls()

    /// The last hour, for the phone's detail view.
    private(set) var history = HistoryStore()
    private var alertRules = AlertRules()

    /// Disks change slowly, and reading every temperature sensor was half the agent's work.
    private static let diskInterval: TimeInterval = 10
    private static let thermalInterval: TimeInterval = 5
    private var lastDisks = Date.distantPast
    private var lastThermal = Date.distantPast
    private var cachedDisks: [DiskStats] = []
    private var cachedThermal: ThermalStats?

    func collect(presence: PresenceStats) -> StatsMessage {
        let now = Date()
        if now.timeIntervalSince(lastDisks) >= Self.diskInterval {
            cachedDisks = diskSampler.sample()
            lastDisks = now
        }
        if now.timeIntervalSince(lastThermal) >= Self.thermalInterval {
            cachedThermal = temperatureSampler.sample()
            lastThermal = now
        }
        let memory = memorySampler.sample()
        let timeMachine = timeMachineSampler.sample()
        let alerts = alertRules.evaluate(now: now, thermal: cachedThermal, disks: cachedDisks,
                                         swapUsed: memory.swapUsedBytes, timeMachine: timeMachine)

        let stats = StatsMessage(timestamp: Int64(now.timeIntervalSince1970 * 1000),
                            cpu: cpuSampler.sample(),
                            memory: memory,
                            gpu: gpuSampler.sample(),
                            network: networkSampler.sample(),
                            disks: cachedDisks,
                            thermal: cachedThermal,
                            power: powerSampler.sample(),
                            nowPlaying: nowPlaying.value,
                            claude: claude.value,
                            gemini: gemini.value,
                            tasks: tasks.value,
                            presence: presence,
                            controls: controls.state(),
                            timeMachine: timeMachine,
                            alerts: alerts)
        history.add(stats)
        return stats
    }
}
