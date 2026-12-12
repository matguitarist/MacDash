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

    /// Disks are refreshed every N samples (≈10 s at the default 1 s interval).
    private let diskRefreshInterval = 10
    private var samplesSinceDiskRefresh = Int.max
    private var cachedDisks: [DiskStats] = []

    func collect() -> StatsMessage {
        if samplesSinceDiskRefresh >= diskRefreshInterval {
            cachedDisks = diskSampler.sample()
            samplesSinceDiskRefresh = 0
        }
        samplesSinceDiskRefresh += 1

        return StatsMessage(timestamp: Int64(Date().timeIntervalSince1970 * 1000),
                            cpu: cpuSampler.sample(),
                            memory: memorySampler.sample(),
                            gpu: gpuSampler.sample(),
                            network: networkSampler.sample(),
                            disks: cachedDisks,
                            thermal: temperatureSampler.sample(),
                            power: powerSampler.sample(),
                            nowPlaying: nowPlaying.value,
                            claude: claude.value,
                            gemini: gemini.value,
                            tasks: tasks.value,
                            presence: PresenceSampler.sample(),
                            controls: controls.state(),
                            timeMachine: timeMachineSampler.sample())
    }
}
