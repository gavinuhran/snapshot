import Foundation

/// Decides which media items to purge when the calendar day rolls over.
///
/// Rules:
///   - An item with dayKey == today is always kept.
///   - An item with dayKey != today is purged iff it is `.uploaded`
///     (Google Photos has the canonical copy).
///   - Items not yet uploaded survive the rollover so they can finish.
///     They won't appear in today's roll (the view filters by today's dayKey),
///     but the upload coordinator will keep retrying until they succeed.
///
/// Pure logic, no I/O — `evaluate` returns the set of IDs to purge so it's trivial to test.
struct DailyRolloverEngine {

    struct Plan: Equatable {
        var purgeIDs: [UUID]
        var skippedPendingIDs: [UUID]
    }

    func evaluate(items: [MediaItem], now: Date, calendar: Calendar = .current) -> Plan {
        let today = now.dayKey(calendar: calendar)
        var purge: [UUID] = []
        var skipped: [UUID] = []
        for item in items where item.dayKey != today {
            if item.status.isUploaded {
                purge.append(item.id)
            } else {
                skipped.append(item.id)
            }
        }
        return Plan(purgeIDs: purge, skippedPendingIDs: skipped)
    }
}

/// Applies the engine's plan against a live `MediaStore`. Kept separate from the
/// pure `evaluate` so the decision logic stays trivially unit-testable.
@MainActor
struct DailyRolloverRunner {

    let store: MediaStore
    let engine: DailyRolloverEngine

    init(store: MediaStore, engine: DailyRolloverEngine = DailyRolloverEngine()) {
        self.store = store
        self.engine = engine
    }

    func run(now: Date = Date()) {
        let plan = engine.evaluate(items: store.items, now: now)
        EventLogger.shared.log(.rolloverEvaluated, metadata: [
            "purge": String(plan.purgeIDs.count),
            "skip":  String(plan.skippedPendingIDs.count),
        ])
        for id in plan.purgeIDs {
            store.remove(id: id)
            EventLogger.shared.log(.rolloverPurgedItem, metadata: ["id": id.uuidString])
        }
        for id in plan.skippedPendingIDs {
            EventLogger.shared.log(.rolloverSkippedPending, metadata: ["id": id.uuidString])
        }
        store.pruneEmptyDayDirectories()
    }
}
