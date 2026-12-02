import Foundation
import BackgroundTasks
import CryptoKit
import Security

// MARK: - ReadingStore
//
// Durable, append-only storage for every SensorReading the app records.
//
// Two files are written for each reading:
//   1. Archive  — Documents/WorldPulse_Data/readings_YYYY-MM-DD.jsonl (UTC day)
//      The permanent local record. PrivacyView's CSV export, the reading
//      counters, and "Delete Sensor Readings" all operate on this folder.
//   2. Outbox   — Application Support/WorldPulse/outbox.jsonl
//      Readings not yet accepted by the backend. Lines are removed only
//      after the server returns HTTP 2xx, so nothing is lost when the
//      network drops (e.g. during a storm) or the app is killed.
//
// One JSON object per line, encoded with ISO-8601 dates, which matches the
// format PrivacyView's exporter already parses.
actor ReadingStore {
    static let shared = ReadingStore()

    /// Outbox is trimmed to this many readings (oldest dropped first) so a
    /// long backend outage cannot fill the device.
    static let maxOutboxLines = 50_000

    private let fm = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let dayFormatter: DateFormatter
    private var cachedCount: Int?
    /// Outbox line count, loaded once then tracked in memory. Previously the
    /// whole outbox file was re-read on every append (CPU/battery cost that
    /// grew with the backlog).
    private var cachedOutboxCount: Int?

    init() {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        encoder = e
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        decoder = d
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        dayFormatter = f
    }

    // MARK: Locations

    nonisolated var archiveDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("WorldPulse_Data", isDirectory: true)
    }

    private var outboxURL: URL {
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("WorldPulse", isDirectory: true)
            .appendingPathComponent("outbox.jsonl")
    }

    private func archiveURL(for date: Date) -> URL {
        archiveDirectory.appendingPathComponent("readings_\(dayFormatter.string(from: date)).jsonl")
    }

    private func archiveFiles() -> [URL] {
        let files = (try? fm.contentsOfDirectory(
            at: archiveDirectory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: Write

    /// Persists readings to the archive and the outbox.
    /// Returns the total number of archived readings afterwards.
    @discardableResult
    func append(_ readings: [SensorReading]) -> Int {
        let before = totalCount()   // count before writing, so new lines aren't double-counted
        guard !readings.isEmpty else { return before }

        // Group by UTC day so a batch spanning midnight lands in the right files.
        var byFile: [URL: Data] = [:]
        var outboxData = Data()
        var written = 0
        for r in readings {
            guard var line = try? encoder.encode(r) else { continue }
            line.append(0x0A) // "\n"
            byFile[archiveURL(for: r.timestamp), default: Data()].append(line)
            outboxData.append(line)
            written += 1
        }
        for (url, data) in byFile { appendData(data, to: url) }
        let outboxBefore = outboxCount()
        appendData(outboxData, to: outboxURL)
        cachedOutboxCount = outboxBefore + written
        trimOutboxIfNeeded()

        let newCount = before + written
        cachedCount = newCount
        return newCount
    }

    private func appendData(_ data: Data, to url: URL) {
        guard !data.isEmpty else { return }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            if !fm.fileExists(atPath: url.path) {
                // Readable after first unlock so background tasks can write/upload.
                fm.createFile(atPath: url.path, contents: nil, attributes: [
                    .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
                ])
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } catch {
            #if DEBUG
            print("WorldPulse ReadingStore: write failed for \(url.lastPathComponent): \(error)")
            #endif
        }
    }

    // MARK: Read

    /// Total readings in the archive. Cached after the first full count.
    func totalCount() -> Int {
        if let c = cachedCount { return c }
        var n = 0
        for f in archiveFiles() { n += lineCount(of: f) }
        cachedCount = n
        return n
    }

    /// Every archived reading, oldest first. Used for the summary CSV export.
    func allReadings() -> [SensorReading] {
        archiveFiles().flatMap { decodeLines(of: $0) }
    }

    /// Oldest readings waiting for upload, plus how many outbox lines they
    /// came from (undecodable lines are counted so they get cleared too).
    func outboxBatch(limit: Int) -> (readings: [SensorReading], lineCount: Int) {
        let lines = nonEmptyLines(of: outboxURL)
        let slice = lines.prefix(limit)
        let readings = slice.compactMap { try? decoder.decode(SensorReading.self, from: Data($0.utf8)) }
        return (readings, slice.count)
    }

    /// Readings of one type since `since`, from the last two daily archive
    /// files (24 h spans at most two UTC days).
    func readings(sensorType: String, since: Date) -> [SensorReading] {
        archiveFiles().suffix(2)
            .flatMap { decodeLines(of: $0) }
            .filter { $0.sensorType == sensorType && $0.timestamp >= since }
    }

    func outboxCount() -> Int {
        if let c = cachedOutboxCount { return c }
        let c = lineCount(of: outboxURL)
        cachedOutboxCount = c
        return c
    }

    // MARK: Remove

    /// Drops the first `count` lines of the outbox after a successful upload.
    func removeFromOutbox(count: Int) {
        guard count > 0 else { return }
        let remaining = nonEmptyLines(of: outboxURL).dropFirst(count)
        rewriteOutbox(Array(remaining))
    }

    /// Deletes all local readings (archive + outbox).
    func deleteAll() {
        for f in archiveFiles() { try? fm.removeItem(at: f) }
        try? fm.removeItem(at: outboxURL)
        cachedCount = 0
        cachedOutboxCount = 0
    }

    /// Forget the cached count, e.g. after files were deleted outside the store.
    func invalidateCount() { cachedCount = nil }

    // MARK: Helpers

    private func trimOutboxIfNeeded() {
        guard outboxCount() > Self.maxOutboxLines else { return }   // cheap check
        let lines = nonEmptyLines(of: outboxURL)
        rewriteOutbox(Array(lines.suffix(Self.maxOutboxLines)))
    }

    private func rewriteOutbox(_ lines: [String]) {
        cachedOutboxCount = lines.count
        if lines.isEmpty { try? fm.removeItem(at: outboxURL); return }
        let text = lines.joined(separator: "\n") + "\n"
        try? Data(text.utf8).write(to: outboxURL, options: [
            .atomic, .completeFileProtectionUntilFirstUserAuthentication
        ])
    }

    private func nonEmptyLines(of url: URL) -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    private func lineCount(of url: URL) -> Int {
        guard let data = try? Data(contentsOf: url) else { return 0 }
        return data.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
    }

    private func decodeLines(of url: URL) -> [SensorReading] {
        nonEmptyLines(of: url).compactMap {
            try? decoder.decode(SensorReading.self, from: Data($0.utf8))
        }
    }
}

// MARK: - UploadService

actor UploadService {
    static let shared = UploadService()

    /// The backend at `base` is not deployed yet. While this is false, readings
    /// are stored locally (archive + outbox) and no network requests are made.
    /// Flip to true once /v1/sensor-data is live; the outbox then drains.
    static let backendEnabled = false

    private let base = "https://api.worldpulse.io/v1"
    private let batchSize = 500

    // Retry state: exponential backoff with jitter, honoring Retry-After.
    private var consecutiveFailures = 0
    private var nextAttemptAt: Date = .distantPast
    private var isFlushing = false

    init() {}

    // MARK: — Record + upload

    /// Persists readings locally, then attempts an upload if one is due.
    /// Readings are never dropped because the network is unavailable.
    func upload(_ r: [SensorReading]) async {
        guard !r.isEmpty else { return }
        let count = await ReadingStore.shared.append(r)
        await MainActor.run { SensorOrchestrator.shared.storedReadingCount = count }
        _ = await flush()
    }

    /// Sends outbox batches until it is empty, a request fails, or the task is
    /// cancelled. Returns true if nothing is left to send (or uploads are off).
    @discardableResult
    func flush(ignoreBackoff: Bool = false) async -> Bool {
        guard Self.backendEnabled else { return true }
        guard !isFlushing else { return false }
        guard ignoreBackoff || Date() >= nextAttemptAt else { return false }
        isFlushing = true
        defer { isFlushing = false }

        while !Task.isCancelled {
            let batch = await ReadingStore.shared.outboxBatch(limit: batchSize)
            if batch.lineCount == 0 { return true }
            if batch.readings.isEmpty {
                // Only corrupt lines in this slice — clear them and continue.
                await ReadingStore.shared.removeFromOutbox(count: batch.lineCount)
                continue
            }
            switch await send(batch.readings) {
            case .success:
                await ReadingStore.shared.removeFromOutbox(count: batch.lineCount)
                consecutiveFailures = 0
                nextAttemptAt = .distantPast
            case .rejected:
                // 4xx other than 408/429: the payload will never be accepted.
                // Drop it from the outbox (it stays in the local archive).
                await ReadingStore.shared.removeFromOutbox(count: batch.lineCount)
            case .retry(let after):
                consecutiveFailures += 1
                nextAttemptAt = Date().addingTimeInterval(after ?? backoffDelay())
                return false
            }
        }
        return false
    }

    private enum SendResult { case success, rejected, retry(after: TimeInterval?) }

    private func send(_ readings: [SensorReading]) async -> SendResult {
        guard let url = URL(string: "\(base)/sensor-data") else { return .rejected }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        // TODO(backend design): a rotating token can't authenticate a device
        // across days. Pick an anonymous auth scheme (e.g. App Attest) before
        // the backend goes live.
        req.addValue("Bearer \(worldPulseDeviceToken())", forHTTPHeaderField: "Authorization")
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        guard let body = try? e.encode(readings) else { return .rejected }
        req.httpBody = body

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else { return .retry(after: nil) }
            switch http.statusCode {
            case 200...299:
                return .success
            case 408, 429, 500...599:
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                    .flatMap(TimeInterval.init)
                return .retry(after: retryAfter)
            default:
                return .rejected
            }
        } catch {
            return .retry(after: nil)
        }
    }

    /// 30 s, 60 s, 120 s … capped at 1 h, with ±20 % jitter.
    private func backoffDelay() -> TimeInterval {
        let exp = min(Double(consecutiveFailures), 7)
        let base = min(30 * pow(2, exp - 1), 3600)
        return base * Double.random(in: 0.8...1.2)
    }

    // MARK: — Deletion

    /// Deletes all local readings and asks the backend to delete server copies.
    func requestDeletion() async {
        await ReadingStore.shared.deleteAll()
        await MainActor.run { SensorOrchestrator.shared.storedReadingCount = 0 }
        guard Self.backendEnabled,
              let url = URL(string: "\(base)/users/me/data") else { return }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "DELETE"
        // With daily tokens the server can only match today's token; full
        // server-side deletion needs the backend design noted in send().
        req.addValue("Bearer \(worldPulseDeviceToken())", forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: — Background

    /// Called from the io.worldpulse.upload BGProcessingTask.
    nonisolated func handleBackgroundUpload(task: BGProcessingTask) {
        let work = Task {
            await SensorOrchestrator.shared.forceFlush()
            let done = await UploadService.shared.flush(ignoreBackoff: true)
            task.setTaskCompleted(success: done)
        }
        task.expirationHandler = {
            work.cancel()
            task.setTaskCompleted(success: false)
        }
    }
}

// MARK: — Daily rotating device token
//
// Each reading carries a token that changes every UTC day:
//   token = first 16 bytes of HMAC-SHA256(deviceSecret, "yyyy-MM-dd"), hex.
// The 32-byte secret is generated on the device, kept in the Keychain and
// never transmitted, so readings from different days cannot be linked to
// each other without it. (Previously one permanent token tagged every
// reading, which made the full history linkable.)

private let deviceSecretKey = "com.worldpulse.device_secret_v2"

private let deviceSecret: SymmetricKey = {
    let q: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrAccount: deviceSecretKey,
        kSecReturnData: true,
        kSecMatchLimit: kSecMatchLimitOne
    ]
    var ref: AnyObject?
    if SecItemCopyMatching(q as CFDictionary, &ref) == errSecSuccess,
       let data = ref as? Data, data.count == 32 {
        return SymmetricKey(data: data)
    }
    // First run of this version: remove the legacy permanent token.
    SecItemDelete([kSecClass: kSecClassGenericPassword,
                   kSecAttrAccount: "com.worldpulse.device_token"] as CFDictionary)
    let key = SymmetricKey(size: .bits256)
    let data = key.withUnsafeBytes { Data($0) }
    let add: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrAccount: deviceSecretKey,
        kSecValueData: data,
        kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    ]
    SecItemDelete([kSecClass: kSecClassGenericPassword,
                   kSecAttrAccount: deviceSecretKey] as CFDictionary)
    SecItemAdd(add as CFDictionary, nil)
    return key
}()

private let utcDayFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

func worldPulseDeviceToken(for date: Date = Date()) -> String {
    let day = utcDayFormatter.string(from: date)
    let mac = HMAC<SHA256>.authenticationCode(for: Data(day.utf8), using: deviceSecret)
    return Data(mac).prefix(16).map { String(format: "%02x", $0) }.joined()
}

// MARK: — Summary CSV export for PrivacyView
extension UploadService {
    /// Builds a CSV of every archived reading and writes it to a temp file.
    func exportSummaryCSV() async -> URL? {
        await SensorOrchestrator.shared.forceFlush()
        let readings = await ReadingStore.shared.allReadings()
        guard !readings.isEmpty else { return nil }

        let header = [
            "timestamp_utc", "local_timestamp", "utc_offset",
            "sensor_type", "value", "confidence",
            "grid_cell_lat", "grid_cell_lon", "grid_resolution_km",
            "station_pressure_hpa", "sea_level_pressure_hpa",
            "altitude_m", "altitude_offset_hpa",
            "battery_level", "is_charging",
            "location_accuracy_m", "location_method",
            "privacy_epsilon", "anonymization_version",
            "event_triggered", "event_type",
            "app_version", "ios_version",
            "device_model", "motion_state", "device_id_token",
            "tendency_window_h", "tendency_uncertainty_hpa",
            "tendency_samples", "tendency_steps",
            "pressure_noise_hpa", "thermal_state"
        ].joined(separator: ",")

        let df = ISO8601DateFormatter()
        df.formatOptions = [.withInternetDateTime]

        // RFC 4180 quoting: hardware IDs like "iPhone16,2" contain commas.
        func q(_ s: String) -> String {
            guard s.contains(",") || s.contains("\"") || s.contains("\n") else { return s }
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }

        let rows: [String] = readings.map { r in
            [
                df.string(from: r.timestamp),
                r.localTimestamp,
                r.utcOffset,
                r.sensorType,
                String(format: "%.6f", r.value),
                String(format: "%.4f", r.confidence),
                "\(r.gridCell.lat)",
                "\(r.gridCell.lon)",
                String(format: "%.1f", r.gridResolutionKm),
                String(format: "%.4f", r.stationPressureHPa),
                String(format: "%.4f", r.seaLevelPressureHPa),
                String(format: "%.2f", r.altitudeM),
                String(format: "%.4f", r.altitudeOffsetHPa),
                String(format: "%.4f", r.batteryLevel),
                r.isCharging ? "true" : "false",
                String(format: "%.1f", r.locationAccuracyM),
                r.locationMethod,
                String(format: "%.2f", r.privacyEpsilon),
                r.anonymizationVersion,
                r.eventTriggered ? "true" : "false",
                r.eventType,
                q(r.appVersion),
                q(r.iosVersion),
                q(r.deviceModel),
                q(r.motionState),
                q(r.deviceIdToken),
                "\(r.tendencyWindowHours)",
                String(format: "%.4f", r.tendencyUncertaintyHPa),
                "\(r.tendencySampleCount)",
                "\(r.tendencyStepCount)",
                String(format: "%.4f", r.pressureNoiseHPa),
                q(r.thermalState)
            ].joined(separator: ",")
        }

        let csv = ([header] + rows).joined(separator: "\n")
        let filename = "worldpulse_summary_\(Int(Date().timeIntervalSince1970)).csv"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(filename)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: — Local reading count for DashboardView
extension UploadService {
    /// Number of readings stored on this device (archive), for display.
    @MainActor
    func localReadingCount() -> Int {
        SensorOrchestrator.shared.storedReadingCount
    }
}
