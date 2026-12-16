import ArgumentParser
import AbacaMirrorCore
import EventKit
import Foundation
import Darwin

// MARK: - Root Command

/// Root command for the AbacaMirror CLI.
///
/// `AbacaMirror` acts as the top-level entry point that dispatches to
/// subcommands. Run `abacamirror --help` for usage information.
@main
struct AbacaMirror: ParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "abacamirror",
        abstract: "Calendar event mirroring tool for macOS",
        subcommands: [
            Version.self,
            Calendars.self,
            Rules.self,
            Sync.self,
            Retag.self,
            Logs.self,
            Status.self,
            Agent.self
        ]
    )
}
