import Foundation
import os

/// Lightweight structured logger so the rest of the app doesn't sprinkle `print` everywhere.
final class EventLogger {

    static let shared = EventLogger()

    private let logger = Logger(subsystem: "com.gavinuhran.Snapshot", category: "app")

    enum Event: String {
        case authStart, authSuccess, authFailure, authSignOut
        case captureStart, captureSucceeded, captureFailed
        case uploadStart, uploadSucceeded, uploadFailed, uploadRetry
        case rolloverEvaluated, rolloverPurgedItem, rolloverSkippedPending
        case storeLoaded, storeWriteFailed
    }

    func log(_ event: Event, message: String? = nil, metadata: [String: String] = [:]) {
        let metaString = metadata.isEmpty
            ? ""
            : " " + metadata.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        if let message {
            logger.info("\(event.rawValue, privacy: .public): \(message, privacy: .public)\(metaString, privacy: .public)")
        } else {
            logger.info("\(event.rawValue, privacy: .public)\(metaString, privacy: .public)")
        }
    }

    func logError(_ event: Event, error: Error, metadata: [String: String] = [:]) {
        let metaString = metadata.isEmpty
            ? ""
            : " " + metadata.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        logger.error("\(event.rawValue, privacy: .public): \(error.localizedDescription, privacy: .public)\(metaString, privacy: .public)")
    }
}
