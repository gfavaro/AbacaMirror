import ArgumentParser
import AbacaMirrorCore
import EventKit
import Foundation
import Darwin

// MARK: - Retag Subcommand

extension AbacaMirror {

    /// Rewrites managed blockers to the current notes format.
    ///
    /// Blockers whose source event never changes are never rewritten by a
    /// sync, so pre-rename "Managed by CalMirror" notes (and blockers
    /// missing the human-readable `Origin:` label line) persist until this
    /// sweep runs. Only notes change; the origin chain is preserved.
    ///
    /// Usage:
    /// ```
    /// abacamirror retag            # rewrite outdated blocker notes
    /// abacamirror retag --dry-run  # report counts without writing
    /// ```
    ///
    /// Exit codes:
    /// - 0: Sweep completed without errors
    /// - 1: Sweep completed with per-calendar or write errors
    /// - 3: No rules configured
    /// - 4: Calendar access denied
    struct Retag: ParsableCommand {

        static let configuration = CommandConfiguration(
            abstract: "Rewrite blocker notes (tag + origin label)"
        )

        @Flag(name: .long, help: "Report counts without writing to EventKit")
        var dryRun = false

        func run() throws {
            requireCalendarAccess()

            // Same cross-process lock as sync: retag writes calendar events
            // and must not race a sync doing the same.
            let mutationLock = try ProcessMutationLock.acquire(wait: true)
            defer { mutationLock.release() }

            let ruleStore = RuleStore()
            let allRules = try ruleStore.loadRulesChecked()
            guard !allRules.isEmpty else {
                print("No rules configured. Use 'abacamirror rules add' to create one.")
                Darwin.exit(3)
            }

            let syncEngine = SyncEngine(
                syncRecordStore: try SyncRecordStore(),
                syncLogStore: try SyncLogStore()
            )
            let report = syncEngine.retag(rules: allRules, dryRun: dryRun)

            let prefix = dryRun ? "Dry run" : "Retag"
            let changedVerb = dryRun ? "to rewrite" : "rewritten"
            print("\(prefix) completed: \(report.scanned) scanned, "
                + "\(report.managed) managed blockers, "
                + "\(report.changed) \(changedVerb), "
                + "\(report.alreadyOK) already up to date")
            if !report.labelsApplied.isEmpty {
                print("Origin labels: \(report.labelsApplied.joined(separator: ", "))")
            }
            for error in report.errors {
                writeToStderr("  error: \(error)")
            }
            if !report.errors.isEmpty {
                Darwin.exit(1)
            }
        }
    }
}
