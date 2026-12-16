import Foundation

/// Reads and writes the notes field of AbacaMirror blockers.
///
/// A blocker's notes hold the ``CalendarService/blockerNotesTag`` line, an
/// optional human-readable `Origin:` line naming where the blocker came
/// from, and an `Origins:` line listing the identifiers of every calendar
/// the blocker derives from, oldest first:
///
/// ```text
/// Managed by AbacaMirror
/// Origin: Leclerc
/// Origins: <calendar A id>, <calendar B id>
/// ```
///
/// The origin chain is what prevents mirror loops. With two rules A→B and B→A,
/// the blocker created in B would otherwise be mirrored back into A, then into
/// B again, and so on. Because rules can legitimately be chained (A→B, B→C),
/// blockers cannot simply be ignored as source events; instead a blocker is
/// only refused when the rule's target calendar is one of its origins.
///
/// Calendar identifiers are opaque local UUIDs: they reveal nothing about the
/// source events. The `Origin:` label, by contrast, is deliberately visible
/// to whoever can see the target calendar, so a blocker can be traced back
/// to its source at a glance. Storing the chain on the event itself keeps
/// the loop protection stateless, so it survives the loss of the sync
/// record files.
enum BlockerNotes {

    /// Prefix of the notes line listing the origin calendar identifiers.
    private static let originsPrefix = "Origins:"

    /// Prefix of the human-readable origin label line.
    private static let originLabelPrefix = "Origin:"

    /// Builds the notes of a blocker deriving from the given calendars.
    ///
    /// - Parameters:
    ///   - origins: Origin calendar identifiers, oldest first.
    ///   - originLabels: Human-readable label per origin identifier. Labels
    ///     are shown in origin order on an `Origin:` line; the line is
    ///     omitted when no origin resolves to a label.
    static func compose(origins: [String], originLabels: [String: String] = [:]) -> String {
        var lines = [CalendarService.blockerNotesTag]
        let labels = origins.compactMap { originLabels[$0].flatMap(sanitizedLabel) }
        if !labels.isEmpty {
            lines.append("\(originLabelPrefix) \(labels.joined(separator: " · "))")
        }
        if !origins.isEmpty {
            lines.append("\(originsPrefix) \(origins.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    /// Rewrites a managed blocker's notes in the current format: current
    /// tag, refreshed `Origin:` label line, and the recorded origin chain
    /// preserved exactly. Unknown extra lines (e.g. text appended by a
    /// calendar server) are kept after the managed lines.
    ///
    /// - Parameters:
    ///   - notes: The blocker's current notes.
    ///   - originLabels: Human-readable label per origin identifier.
    /// - Returns: The new notes, or `nil` when the event is not a managed
    ///   blocker or its notes are already in the current format.
    static func retagged(notes: String?, originLabels: [String: String]) -> String? {
        guard let notes, isManaged(notes) else { return nil }

        let extras = notes
            .components(separatedBy: .newlines)
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed != CalendarService.blockerNotesTag
                    && trimmed != CalendarService.legacyBlockerNotesTag
                    && !trimmed.hasPrefix(originsPrefix)
                    && !trimmed.hasPrefix(originLabelPrefix)
            }
        // Drop blank lines a server may have added around the extras; the
        // managed lines above them are rebuilt canonically either way.
        let trimmedExtras = extras.drop(while: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            .reversed().drop(while: { $0.trimmingCharacters(in: .whitespaces).isEmpty }).reversed()

        var result = compose(origins: origins(fromNotes: notes), originLabels: originLabels)
        if !trimmedExtras.isEmpty {
            result += "\n" + trimmedExtras.joined(separator: "\n")
        }
        return result == notes ? nil : result
    }

    /// Makes a label safe for the single-line `Origin:` format: whitespace
    /// (including newlines) collapses to single spaces and the `·`
    /// separator is replaced, so one label can never masquerade as two.
    /// Returns `nil` for labels that are empty once sanitized.
    static func sanitizedLabel(_ label: String) -> String? {
        let collapsed = label
            .replacingOccurrences(of: "·", with: "-")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    /// Derives the short origin label shown on the `Origin:` line from a
    /// rule title. Directional titles name both ends ("pessoal to
    /// leclerc", "EVT to Lec"); only the origin end belongs on a blocker
    /// that already sits in the destination calendar, so the label is the
    /// part before the first " to " (case-insensitive), trimmed, with its
    /// first letter capitalised and the rest preserved. A title without
    /// " to " is used whole ("Xom" stays "Xom").
    ///
    /// - Returns: The label, or `nil` when nothing usable remains (empty
    ///   title, or a title starting with "to"), leaving the caller to fall
    ///   back to the calendar title.
    static func originLabel(fromRuleTitle title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let head: Substring
        if let separator = trimmed.range(
            of: #"(?:^|\s)to\s+"#, options: [.regularExpression, .caseInsensitive]
        ) {
            head = trimmed[..<separator.lowerBound]
        } else {
            head = trimmed[...]
        }
        let label = head.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = label.first else { return nil }
        return first.uppercased() + label.dropFirst()
    }

    /// Whether the notes identify an event as an AbacaMirror blocker,
    /// including blockers written before the rename from CalMirror.
    static func isManaged(_ notes: String?) -> Bool {
        guard let notes else { return false }
        return notes.contains(CalendarService.blockerNotesTag)
            || notes.contains(CalendarService.legacyBlockerNotesTag)
    }

    /// Extracts the origin chain from an event's notes.
    ///
    /// Returns an empty array for events that are not AbacaMirror blockers (an
    /// `Origins:` line typed by a user is never trusted) and for blockers
    /// created before origins were recorded. Parsing is lenient on whitespace
    /// and line endings because calendar servers may rewrite the notes.
    static func origins(fromNotes notes: String?) -> [String] {
        guard let notes, isManaged(notes) else { return [] }

        let originsLine = notes
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix(originsPrefix) }
        guard let originsLine else { return [] }

        return originsLine
            .dropFirst(originsPrefix.count)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Computes the origin chain of the blocker mirroring a source event:
    /// the source event's own chain (when it is itself a blocker) extended
    /// with the calendar it is read from.
    ///
    /// - Parameters:
    ///   - sourceNotes: Notes of the source event.
    ///   - sourceCalendarIdentifier: Identifier of the rule's source calendar.
    static func originsForBlocker(sourceNotes: String?, sourceCalendarIdentifier: String) -> [String] {
        let inherited = origins(fromNotes: sourceNotes)
        return inherited.contains(sourceCalendarIdentifier)
            ? inherited
            : inherited + [sourceCalendarIdentifier]
    }

    /// Whether mirroring a source event into the target calendar would send a
    /// blocker back to a calendar it derives from.
    ///
    /// - Parameters:
    ///   - sourceNotes: Notes of the source event.
    ///   - targetCalendarIdentifier: Identifier of the rule's target calendar.
    static func wouldLoop(sourceNotes: String?, targetCalendarIdentifier: String) -> Bool {
        origins(fromNotes: sourceNotes).contains(targetCalendarIdentifier)
    }
}
