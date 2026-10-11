import Foundation
import HardwareBridge

public enum PulsePaths {
    public static var support: URL {
        if let override = ProcessInfo.processInfo.environment["PULSE_TEST_SUPPORT"] {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pulse", isDirectory: true)
    }
}
private struct HistoryBin {
    var id: String, time: Int64, last: Double, minimum: Double, maximum: Double, area: Double,
        duration: Double, lastTime: Double, segment: Int
}
public struct HistoryExport: Codable, Sendable {
    public let schemaVersion: Int, appVersion: String, exportedAt: Date, windowSeconds: Int,
        capabilities: [Metric], history: [String: [HistoryPoint]]
}
public actor HistoryStore {
    private var database: OpaquePointer?
    private var pending: [String: HistoryBin] = [:]
    private var previous: [String: (Double, Double)] = [:]
    private var segment = 0
    private var metricSegments: [String: Int] = [:]
    private var lastSnapshot: Double?
    private var lastFlush: Double = 0
    private var lastCompact: Double = 0
    private var storageIssue: String?
    private var initialized = false
    public var issue: String? {
        ensureOpen()
        return storageIssue
    }
    public let url: URL
    public init(directory: URL = PulsePaths.support) {
        url = directory.appendingPathComponent("history-v1.sqlite")
    }
    private func ensureOpen() {
        guard !initialized else { return }
        initialized = true
        let directory = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
        } catch {
            storageIssue = "History directory could not be created: \(error.localizedDescription)"
            return
        }
        if sqlite3_open(url.path, &database) != SQLITE_OK {
            storageIssue = "History database could not be opened."
            return
        }
        sqlite3_busy_timeout(database, 1000)
        let schema =
            "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA user_version=1; CREATE TABLE IF NOT EXISTS history(metric TEXT NOT NULL,t INTEGER NOT NULL,res INTEGER NOT NULL,v REAL NOT NULL,lo REAL NOT NULL,hi REAL NOT NULL,area REAL NOT NULL,duration REAL NOT NULL,lastTime REAL NOT NULL,segment INTEGER NOT NULL,PRIMARY KEY(metric,t,res,segment)); CREATE INDEX IF NOT EXISTS history_time ON history(t);"
        if sqlite3_exec(database, schema, nil, nil, nil) != SQLITE_OK {
            sqlite3_close(database)
            database = nil
            let backup = directory.appendingPathComponent(
                "history-damaged-\(Int(Date().timeIntervalSince1970)).sqlite")
            try? FileManager.default.moveItem(at: url, to: backup)
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + "-wal"))
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + "-shm"))
            if sqlite3_open(url.path, &database) == SQLITE_OK,
                sqlite3_exec(database, schema, nil, nil, nil) == SQLITE_OK
            {
                storageIssue =
                    "History was damaged. A fresh database was created; the damaged file was preserved locally."
            } else {
                storageIssue = "History recovery failed."
            }
        }
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(
            database, "SELECT COALESCE(MAX(segment),0)+1 FROM history", -1, &statement, nil)
            == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW
        {
            segment = Int(sqlite3_column_int(statement, 0))
        }
        sqlite3_finalize(statement)
    }
    deinit { sqlite3_close(database) }
    public func record(_ snapshot: Snapshot, expectedInterval: Double = 1) {
        ensureOpen()
        let time = snapshot.date.timeIntervalSince1970
        if let last = lastSnapshot, (time - last > max(10, expectedInterval * 3) || time <= last) {
            segment += 1
            previous.removeAll()
            metricSegments.removeAll()
        }
        lastSnapshot = time
        for m in snapshot.metrics {
            guard m.status == .live, let value = m.value, value.isFinite, let sampled = m.sampledAt
            else {
                if previous.removeValue(forKey: m.id) != nil {
                    segment += 1
                    metricSegments[m.id] = segment
                }
                continue
            }
            let stamp = sampled.timeIntervalSince1970
            if let prev = previous[m.id], stamp <= prev.1 { continue }
            var duration = 0.0, area = 0.0, minimum = value, maximum = value
            if let (old, t) = previous[m.id], stamp > t {
                if stamp - t <= max(m.freshness, expectedInterval * 3) {
                    duration = stamp - t
                    area = (old + value) * 0.5 * duration
                    minimum = min(old, value)
                    maximum = max(old, value)
                } else {
                    segment += 1
                    metricSegments[m.id] = segment
                }
            }
            previous[m.id] = (value, stamp)
            if metricSegments[m.id] == nil { metricSegments[m.id] = segment }
            let currentSegment = metricSegments[m.id]!
            let bucket = Int64(floor(stamp / 5) * 5), key = "\(m.id)|\(bucket)|\(currentSegment)"
            // The mean integrates both measured endpoints. Keep that same range
            // when the interval crosses a bin or persistence-flush boundary.
            if var bin = pending[key] {
                bin.last = value
                bin.minimum = min(bin.minimum, minimum)
                bin.maximum = max(bin.maximum, maximum)
                bin.area += area
                bin.duration += duration
                bin.lastTime = stamp
                pending[key] = bin
            } else {
                pending[key] = HistoryBin(
                    id: m.id, time: bucket, last: value, minimum: minimum, maximum: maximum,
                    area: area, duration: duration, lastTime: stamp, segment: currentSegment)
            }
        }
        if time - lastFlush >= 10 {
            flush()
            lastFlush = time
        }
        if time - lastCompact >= 300 {
            compact(now: time)
            lastCompact = time
        }
    }
    public func flush() {
        ensureOpen()
        guard let db = database, !pending.isEmpty else { return }
        let sql =
            "INSERT INTO history VALUES(?,?,0,?,?,?,?,?,?,?) ON CONFLICT(metric,t,res,segment) DO UPDATE SET v=excluded.v,lo=MIN(history.lo,excluded.lo),hi=MAX(history.hi,excluded.hi),area=history.area+excluded.area,duration=history.duration+excluded.duration,lastTime=excluded.lastTime;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            storageIssue = "History write could not be prepared."
            return
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil)
        var success = true
        for bin in pending.values {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            _ = bin.id.withCString {
                sqlite3_bind_text(
                    statement, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
            sqlite3_bind_int64(statement, 2, bin.time)
            sqlite3_bind_double(statement, 3, bin.last)
            sqlite3_bind_double(statement, 4, bin.minimum)
            sqlite3_bind_double(statement, 5, bin.maximum)
            sqlite3_bind_double(statement, 6, bin.area)
            sqlite3_bind_double(statement, 7, bin.duration)
            sqlite3_bind_double(statement, 8, bin.lastTime)
            sqlite3_bind_int(statement, 9, Int32(bin.segment))
            if sqlite3_step(statement) != SQLITE_DONE {
                success = false
                break
            }
        }
        sqlite3_exec(db, success ? "COMMIT" : "ROLLBACK", nil, nil, nil)
        if success {
            pending.removeAll()
        } else {
            storageIssue = "History persistence failed. Live readings remain available."
            if pending.count > 10000 { pending.removeAll() }
        }
    }
    private func compact(now: Double) {
        guard let db = database else { return }
        let cutoff = Int64(now) - 900, expiry = Int64(now) - 86400
        // An isolated real sample has no measured interval, so area/duration
        // cannot define its mean. Retain the measured value without adding coverage.
        let sql =
            "BEGIN IMMEDIATE; INSERT INTO history SELECT metric,(t/60)*60,1,CASE WHEN SUM(duration)>0 THEN SUM(area)/SUM(duration) ELSE AVG(v) END,MIN(lo),MAX(hi),SUM(area),SUM(duration),MAX(lastTime),segment FROM history WHERE res=0 AND t<\(cutoff) GROUP BY metric,t/60,segment ON CONFLICT(metric,t,res,segment) DO UPDATE SET v=excluded.v,lo=MIN(history.lo,excluded.lo),hi=MAX(history.hi,excluded.hi),area=history.area+excluded.area,duration=history.duration+excluded.duration,lastTime=MAX(history.lastTime,excluded.lastTime); DELETE FROM history WHERE res=0 AND t<\(cutoff); DELETE FROM history WHERE t<\(expiry); COMMIT;"
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            storageIssue = "History retention maintenance failed."
        }
    }
    public func points(id: String, window: HistoryWindow, now: Date = Date(), limit: Int = 240)
        -> [HistoryPoint]
    {
        ensureOpen()
        guard let db = database else { return [] }
        var stmt: OpaquePointer?
        let bucket = max(5, window.rawValue / max(1, limit)),
            start = now.timeIntervalSince1970 - Double(window.rawValue)
        // Earlier versions compacted zero-duration singletons to v=0. Their
        // equal measured extrema recover the exact original sample, including
        // genuine zero, without guessing a value or inventing covered time.
        let sql =
            "SELECT MAX(lastTime),CASE WHEN SUM(duration)>0 THEN SUM(area)/SUM(duration) ELSE AVG(CASE WHEN duration=0 AND lo=hi THEN lo ELSE v END) END,MIN(lo),MAX(hi),SUM(duration),segment,t/\(bucket) FROM history WHERE metric=? AND lastTime>=? AND lastTime<=? GROUP BY t/\(bucket),segment ORDER BY MAX(lastTime);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        _ = id.withCString {
            sqlite3_bind_text(stmt, 1, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        sqlite3_bind_double(stmt, 2, start)
        sqlite3_bind_double(stmt, 3, now.timeIntervalSince1970)
        var grouped: [String: HistoryPoint] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let time = sqlite3_column_double(stmt, 0),
                databaseSegment = Int(sqlite3_column_int(stmt, 5))
            let key = "\(sqlite3_column_int64(stmt,6))|\(databaseSegment)"
            grouped[key] = HistoryPoint(
                date: Date(timeIntervalSince1970: time), value: sqlite3_column_double(stmt, 1),
                minimum: sqlite3_column_double(stmt, 2), maximum: sqlite3_column_double(stmt, 3),
                weight: sqlite3_column_double(stmt, 4), segment: databaseSegment)
        }
        // Include in-memory bins without forcing a database write for every graph refresh.
        for bin in pending.values
        where bin.id == id && bin.lastTime >= start && bin.lastTime <= now.timeIntervalSince1970 {
            let key = "\(bin.time/Int64(bucket))|\(bin.segment)", old = grouped[key]
            let weight = (old?.weight ?? 0) + bin.duration
            let value =
                weight > 0 ? ((old?.value ?? 0) * (old?.weight ?? 0) + bin.area) / weight : bin.last
            grouped[key] = HistoryPoint(
                date: max(old?.date ?? .distantPast, Date(timeIntervalSince1970: bin.lastTime)),
                value: value, minimum: min(old?.minimum ?? bin.minimum, bin.minimum),
                maximum: max(old?.maximum ?? bin.maximum, bin.maximum), weight: weight,
                segment: bin.segment)
        }
        var result: [HistoryPoint] = []
        var lastTime: Double?
        var lastSegment: Int?
        var chartSegment = 0
        for point in grouped.values.sorted(by: { $0.date < $1.date }) {
            let time = point.date.timeIntervalSince1970
            if lastSegment != point.segment
                || (lastTime.map { time - $0 > Double(max(bucket * 2, 90)) } ?? false)
            {
                chartSegment += 1
            }
            result.append(
                HistoryPoint(
                    date: point.date, value: point.value, minimum: point.minimum,
                    maximum: point.maximum, weight: point.weight, segment: chartSegment))
            lastTime = time
            lastSegment = point.segment
        }
        return Array(result.suffix(max(1, limit)))
    }
    public func export(metrics: [Metric], window: HistoryWindow, json: Bool) throws -> Data {
        flush()
        var all: [String: [HistoryPoint]] = [:]
        let now = Date()
        for metric in metrics {
            all[metric.id] = points(id: metric.id, window: window, now: now, limit: 20000)
        }
        if json {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(
                HistoryExport(
                    schemaVersion: 1, appVersion: "1.0.0", exportedAt: now,
                    windowSeconds: window.rawValue, capabilities: metrics, history: all))
        }
        let dateFormatter = ISO8601DateFormatter()
        func escape(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var lines = [
            "metric_id,name,timestamp,mean_value,unit,minimum,maximum,covered_seconds,segment,source,derived"
        ]
        for m in metrics {
            for p in all[m.id] ?? [] {
                lines.append(
                    [
                        escape(m.id), escape(m.name), escape(dateFormatter.string(from: p.date)),
                        String(p.value), escape(m.unit.rawValue), String(p.minimum),
                        String(p.maximum), String(p.weight), String(p.segment), escape(m.source),
                        String(m.derived),
                    ].joined(separator: ","))
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
    public func clear() {
        ensureOpen()
        pending.removeAll()
        previous.removeAll()
        segment += 1
        sqlite3_exec(
            database, "DELETE FROM history; PRAGMA wal_checkpoint(TRUNCATE); VACUUM;", nil, nil, nil
        )
    }
    public func checkpoint() {
        flush()
        sqlite3_exec(database, "PRAGMA wal_checkpoint(PASSIVE)", nil, nil, nil)
    }
}
