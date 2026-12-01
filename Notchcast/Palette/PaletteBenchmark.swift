import AppKit
import Darwin

/// Times summon, typing and selection on the real palette; set NOTCHCAST_PALETTE_BENCHMARK=<out.json>.
@MainActor
enum PaletteBenchmark {
    private struct Sample: Encodable {
        let scenario: String
        let step: String
        /// Mutation through a forced layout and display of the hosting view.
        let syncMs: Double
        /// Main-thread CPU spent in the settle window, which catches deferred `onChange` work.
        let mainCPUMs: Double
    }

    private static let settle: Duration = .milliseconds(120)

    static func runIfRequested(core: AppCore) {
        guard let path = ProcessInfo.processInfo.environment["NOTCHCAST_PALETTE_BENCHMARK"] else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            let samples = await run(core: core)
            let data = (try? JSONEncoder().encode(samples)) ?? Data()
            FileManager.default.createFile(atPath: path, contents: data)
            NSApp.terminate(nil)
        }
    }

    private static func run(core: AppCore) async -> [Sample] {
        var samples: [Sample] = []
        let palette = core.palette
        let coordinator = core.paletteCoordinator

        for index in 0..<8 {
            samples.append(await measure("idle-hidden", "\(index)", core: core) {})
        }
        coordinator.showPalette(mode: .launcher)
        try? await Task.sleep(for: .seconds(1))
        for index in 0..<8 {
            samples.append(await measure("idle-shown", "\(index)", core: core) {})
        }
        let only = ProcessInfo.processInfo.environment["NOTCHCAST_BENCHMARK_ONLY"]
        let deadline = ContinuousClock.now + .seconds(20)
        func runs(_ phase: String) -> Bool { only == nil || only == phase }
        func again(_ phase: String) -> Bool { only == phase && ContinuousClock.now < deadline }

        if runs("summon") { repeat {
        for index in 0..<12 {
            coordinator.hidePalette(restoreFocus: false)
            coordinator.popToRootNow()
            try? await Task.sleep(for: .milliseconds(150))
            samples.append(
                await measure("summon", "\(index)", core: core) {
                    coordinator.showPalette(mode: .launcher)
                })
        }
        } while again("summon") }
        coordinator.showPalette(mode: .launcher)

        let words = ["safari", "settings", "terminal", "2+2*3", "clipboard", "xyz"]
        if runs("type") { repeat {
        for round in 0..<4 {
            for word in words {
                palette.query = ""
                try? await Task.sleep(for: .milliseconds(150))
                var typed = ""
                for character in word {
                    typed.append(character)
                    let query = typed
                    samples.append(
                        await measure("type", "r\(round) \(query)", core: core) { palette.query = query })
                }
                samples.append(
                    await measure("clear", "r\(round) \(word)", core: core) { palette.query = "" })
            }
        }
        } while again("type") }

        if runs("arrow") { repeat {
        for query in ["", "s"] {
            palette.query = query
            try? await Task.sleep(for: .milliseconds(200))
            for step in 0..<30 {
                samples.append(
                    await measure("arrow", "q=\(query) \(step)", core: core) { palette.selection += 1 })
            }
        }
        } while again("arrow") }

        if runs("clipboard") { repeat {
        for index in 0..<6 {
            samples.append(
                await measure("clipboard", "\(index)", core: core) {
                    coordinator.showPalette(mode: .clipboard)
                })
            for step in 0..<10 {
                samples.append(
                    await measure("clipboard-arrow", "\(index).\(step)", core: core) {
                        palette.selection += 1
                    })
            }
            samples.append(
                await measure("back-to-launcher", "\(index)", core: core) {
                    palette.prepare(mode: .launcher)
                })
        }
        } while again("clipboard") }
        coordinator.hidePalette(restoreFocus: false)
        return samples
    }

    private static func measure(
        _ scenario: String, _ step: String, core: AppCore, _ mutate: () -> Void
    ) async -> Sample {
        let cpuStart = mainThreadCPU()
        let clock = ContinuousClock()
        let start = clock.now
        mutate()
        if let panel = NSApp.windows.first(where: { $0 is PalettePanel && $0.isVisible }) {
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
        }
        let sync = start.duration(to: clock.now)
        try? await Task.sleep(for: settle)
        let cpu = mainThreadCPU() - cpuStart
        return Sample(scenario: scenario, step: step, syncMs: sync.milliseconds, mainCPUMs: cpu * 1000)
    }

    private static func mainThreadCPU() -> Double {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let thread = pthread_mach_thread_np(pthread_self())
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let user = Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
        let system = Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
        return user + system
    }
}

extension Duration {
    fileprivate var milliseconds: Double {
        let (seconds, attoseconds) = components
        return Double(seconds) * 1000 + Double(attoseconds) / 1e15
    }
}
