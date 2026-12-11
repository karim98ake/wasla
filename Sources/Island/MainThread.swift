import Foundation

/// Runs main-actor code from an AppKit, Combine or NotificationCenter callback that is already on the
/// main thread, without `MainActor.assumeIsolated`. On macOS 27.2.1 its executor check crashed the
/// island once (11 Dec 15:48, SIGSEGV in swift_task_isMainExecutorImpl, from the mouse-move monitor,
/// after 5 h 43 of running). Off the main thread it goes there first.
func onMain(_ f: @escaping @MainActor () -> Void) {
    guard Thread.isMainThread else { DispatchQueue.main.async { onMain(f) }; return }
    // same function, isolation dropped: only a type-level mark for a synchronous closure
    unsafeBitCast(f, to: (() -> Void).self)()
}
