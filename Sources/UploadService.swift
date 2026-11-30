import Foundation
import BackgroundTasks
import CryptoKit
import Security

actor UploadService {
    static let shared = UploadService()
    private var token: String
    private let base = "https://api.worldpulse.io/v1"

    // MARK: — Keychain helpers
    static let keychainKey = "com.worldpulse.device_token"

    static func readFromKeychain() -> String? {
        let q: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: keychainKey,
            kSecReturnData:  true,
            kSecMatchLimit:  kSecMatchLimitOne
        ]
        var ref: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &ref) == errSecSuccess,
              let data = ref as? Data,
              let value = String(data: data, encoding: .utf8)
        else { return nil }
        return value
    }

    static func writeToKeychain(_ value: String) {
        let data = Data(value.utf8)
        let del: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: keychainKey
        ]
        SecItemDelete(del as CFDictionary)
        let add: [CFString: Any] = [
            kSecClass:                kSecClassGenericPassword,
            kSecAttrAccount:          keychainKey,
            kSecValueData:            data,
            kSecAttrAccessible:       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(add as CFDictionary, nil)
    }

    init() {
        if let existing = UploadService.readFromKeychain() {
            token = existing
        } else {
            let fresh = SHA256.hash(data: Data(UUID().uuidString.utf8))
                .compactMap { String(format: "%02x", $0) }.joined()
            UploadService.writeToKeychain(fresh)
            token = fresh
        }
    }

    // MARK: — Upload
    func upload(_ r: [SensorReading]) async {
        guard !r.isEmpty, let url = URL(string: "\(base)/sensor-data") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        req.httpBody = try? e.encode(r)
        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: — Deletion
    func requestDeletion() async {
        guard let url = URL(string: "\(base)/users/me/data") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: req)
    }

    // MARK: — Background
    func handleBackgroundUpload(task: BGProcessingTask) {
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        task.setTaskCompleted(success: true)
    }
}

// MARK: — Token accessor for SensorOrchestrator
// Provides the device identity token synchronously for reading enrichment.
// Reads from Keychain via the same path used by UploadService.init().
func worldPulseDeviceToken() -> String {
    if let existing = UploadService.readFromKeychain() {
        return existing
    }
    let fresh = SHA256.hash(data: Data(UUID().uuidString.utf8))
        .compactMap { String(format: "%02x", $0) }.joined()
    UploadService.writeToKeychain(fresh)
    return fresh
}

// MARK: — Summary CSV export for PrivacyView
extension UploadService {
    /// Fetches readings on the MainActor, builds a CSV, writes to a temp file.
    /// Called from PrivacyView inside a Task — returns URL? on the MainActor.
    @MainActor
    func exportSummaryCSV() -> URL? {
        let readings = SensorOrchestrator.shared.recentReadings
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
            "app_version", "ios_version"
        ].joined(separator: ",")

        let df = ISO8601DateFormatter()
        df.formatOptions = [.withInternetDateTime]

        let rows: [String] = readings.map { r in
            [
                df.string(from: r.timestamp),
                r.localTimestamp,
                r.utcOffset,
                r.sensorType,
                String(format: "%.6f", r.value),
                String(format: "%.4f", r.confidence),
                String(format: "%.6f", r.gridCell.lat),
                String(format: "%.6f", r.gridCell.lon),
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
                r.appVersion,
                r.iosVersion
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
    /// Returns the number of readings currently held in SensorOrchestrator.
    /// Called from DashboardView on the MainActor.
    @MainActor
    func localReadingCount() -> Int {
        return SensorOrchestrator.shared.recentReadings.count
    }
}
