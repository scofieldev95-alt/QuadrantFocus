import Foundation
import Observation

/// One stretch of time the focus timer was running.
struct FocusSegment: Codable, Equatable {
    var start: Date
    var end: Date
}

/// Focus history: every stretch the focus timer ran, and every focus session that finished.
/// Saved as JSON in ~/Library/Application Support/QuadrantFocus/focus-history.json.
@MainActor
@Observable
final class FocusLog {
    private(set) var segments: [FocusSegment] = []
    private(set) var finishedSessions: [Date] = []
    /// When the running stretch started, if the focus timer is running now.
    private(set) var openStart: Date?
    /// When history began (first launch with this feature).
    private(set) var firstDay: Date

    @ObservationIgnored private var lastSeen: Date?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var heartbeat: Timer?

    private struct Stored: Codable {
        var segments: [FocusSegment]
        var finishedSessions: [Date]
        var firstDay: Date
        var openStart: Date?
        var lastSeen: Date?
    }

    nonisolated static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("QuadrantFocus", isDirectory: true)
            .appendingPathComponent("focus-history.json")
    }

    /// Pass nil for a log that is never saved (previews and tests).
    init(fileURL: URL? = FocusLog.defaultFileURL) {
        self.fileURL = fileURL
        firstDay = Date()
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let stored = try? Self.decoder.decode(Stored.self, from: data) else { return }
        segments = stored.segments
        finishedSessions = stored.finishedSessions
        firstDay = stored.firstDay
        // The app stopped while focus was running (quit, crash, restart):
        // keep that stretch up to the last time we know the app was alive.
        if let start = stored.openStart, let seen = stored.lastSeen, seen > start {
            segments.append(FocusSegment(start: start, end: seen))
        }
        save()
    }

    /// Sample data for previews and tests.
    init(segments: [FocusSegment], finishedSessions: [Date], firstDay: Date) {
        fileURL = nil
        self.segments = segments
        self.finishedSessions = finishedSessions
        self.firstDay = firstDay
    }

    // MARK: Recording

    /// Call whenever "the focus timer is running" may have changed.
    func setFocusRunning(_ running: Bool, at date: Date = Date()) {
        if running, openStart == nil {
            openStart = date
            lastSeen = date
            startHeartbeat()
            save()
        } else if !running, let start = openStart {
            openStart = nil
            lastSeen = nil
            stopHeartbeat()
            if date.timeIntervalSince(start) >= 1 {
                segments.append(FocusSegment(start: start, end: date))
            }
            save()
        }
    }

    func recordFinishedSession(at date: Date = Date()) {
        finishedSessions.append(date)
        save()
    }

    /// All stretches, including the one running now (cut off at `now`).
    func allSegments(now: Date) -> [FocusSegment] {
        guard let openStart, now > openStart else { return segments }
        return segments + [FocusSegment(start: openStart, end: now)]
    }

    // MARK: Saving

    private func startHeartbeat() {
        stopHeartbeat()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lastSeen = Date()
                self?.save()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
    }

    private func stopHeartbeat() {
        heartbeat?.invalidate()
        heartbeat = nil
    }

    private func save() {
        guard let fileURL else { return }
        let stored = Stored(segments: segments, finishedSessions: finishedSessions,
                            firstDay: firstDay, openStart: openStart, lastSeen: lastSeen)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Self.encoder.encode(stored).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Couldn't save focus history: \(error)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
