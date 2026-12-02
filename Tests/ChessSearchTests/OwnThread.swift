import Foundation

/// Runs long, CPU-bound work, such as a search, on a thread of its own and waits for it.
///
/// Tests run on Swift Concurrency's shared threads, one for each core. A search run on one holds
/// it until it ends, so on a machine with few cores, such as a CI runner, a handful of searches
/// leave no thread for the engine tests' events and timers, which then time out. Run here, the
/// work leaves the shared threads free.
///
/// Check the result with `#expect` after this returns, not inside `work`: an issue recorded on
/// another thread isn't tied to the test.
func onOwnThread<Result: Sendable>(_ work: @escaping @Sendable () -> Result) async -> Result {
    await withCheckedContinuation { continuation in
        let thread = Thread {
            continuation.resume(returning: work())
        }
        // As much stack as SwiftEngine gives its search.
        thread.stackSize = 16 << 20
        thread.start()
    }
}
