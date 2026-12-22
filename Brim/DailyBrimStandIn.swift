import AppKit
import os
import BrimCore

/// Brim Dev only: while it runs, your daily Brim stays closed, so only one island is on screen (your ask, 2026-12-12:
/// both ran at once and the island showed twice). `scripts/try-dev.sh` did this from Terminal; opening Brim Dev any
/// other way (Spotlight, `open`, a login item) skipped it.
/// - Brim Dev starts: a running daily Brim is asked to quit, the normal way (it saves like ⌘Q).
/// - Daily Brim opens while Brim Dev runs: it's asked to quit again (seen in the running apps list).
/// - Brim Dev quits: daily Brim stays closed; open it yourself. (Reopening it on quit, 2026-12-12, brought it back on
///   every build and restart, since the build script quits Brim Dev: your report, "daily Brim is still showing".)
@MainActor
final class DailyBrimStandIn {
    private var runningWatch: NSKeyValueObservation?
    private let log = Logger(subsystem: "com.theojones.Brim", category: "app")

    func start() {
        guard AppIdentity.isDev else { return }
        closeDailyIfRunning()
        // Not `didLaunchApplicationNotification`: macOS doesn't post it for menu bar apps like Brim (checked 12 Dec).
        runningWatch = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.closeDailyIfRunning() }
        }
    }

    /// From `applicationWillTerminate`.
    func stop() {
        runningWatch = nil
    }

    private var asked: Set<pid_t> = []

    private func closeDailyIfRunning() {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.normalBundleID)
        where !app.isTerminated && !asked.contains(app.processIdentifier) {
            asked.insert(app.processIdentifier)
            close(app)
        }
    }

    private func close(_ app: NSRunningApplication) {
        let asked = app.terminate()
        log.notice("Daily Brim: asked to quit while Brim Dev runs (\(asked ? "ok" : "refused", privacy: .public))")
    }
}
