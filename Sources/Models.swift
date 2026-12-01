import Foundation
import CoreLocation

struct GridCell: Codable, Equatable, Hashable {
    let lat: Int
    let lon: Int
    init(_ c: CLLocationCoordinate2D) {
        lat = Int(floor(c.latitude / 0.045))
        lon = Int(floor(c.longitude / 0.045))
    }
}

struct SensorReading: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let sensorType: String
    let gridCell: GridCell
    let value: Double
    let confidence: Double

    // Pilot dataset fields
    var gridResolutionKm: Double = 5.0
    var deviceIdToken: String = ""
    var appVersion: String = "1.0"
    var iosVersion: String = ""
    var batteryLevel: Double = -1.0
    var isCharging: Bool = false
    var locationAccuracyM: Double = 500.0
    var locationMethod: String = "significant"
    var privacyEpsilon: Double = 1.0
    var anonymizationVersion: String = "v1"
    var altitudeM: Double = 0.0          // device altitude in meters
    var altitudeOffsetHPa: Double = 0.0  // pressure correction to sea level
    var stationPressureHPa: Double = 0.0 // raw barometer reading at device altitude
    var seaLevelPressureHPa: Double = 0.0 // altitude-normalized sea level pressure
    var eventTriggered: Bool = false
    var eventType: String = ""
    var localTimestamp: String = ""     // ISO8601 in device local timezone
    var utcOffset: String = ""          // e.g. "-07:00" for PDT

    // Explicit CodingKeys ensures ALL fields are encoded/decoded
    enum CodingKeys: String, CodingKey {
        case id, timestamp, sensorType, gridCell, value, confidence
        case gridResolutionKm, deviceIdToken, appVersion, iosVersion
        case batteryLevel, isCharging, locationAccuracyM, locationMethod
        case privacyEpsilon, anonymizationVersion, eventTriggered, eventType
        case localTimestamp, utcOffset
    }
}


struct WPAlert: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let title: String
    let detail: String
    let type: String
    let severity: String
    let regions: [String]
    let deviceCount: Int
    let confidence: Double
    var timeAgo: String {
        let s = Date().timeIntervalSince(timestamp)
        if s < 60 { return "Just now" }
        if s < 3600 { return "\(Int(s/60))m ago" }
        return "\(Int(s/3600))h ago"
    }
}

enum ConsentCategory: String, CaseIterable, Codable {
    case locationAggregated = "location"
    case environmentalSensors = "environment"
    case audioAnomaly = "audio"
    case healthSignals = "health"
    case networkMesh = "network"
    case computeDonation = "compute"
    // Titles and details must describe what the app actually does today —
    // this text is what users consent to. Raw values are unchanged so saved
    // consents keep working.
    var title: String {
        switch self {
        case .locationAggregated:   return "Approximate Location (5 km)"
        case .environmentalSensors: return "Air Pressure & Motion"
        case .audioAnomaly:         return "Sound Level"
        case .healthSignals:        return "Health Signals (experimental)"
        case .networkMesh:          return "Network Quality"
        case .computeDonation:      return "Device Availability"
        }
    }
    var detail: String {
        switch self {
        case .locationAggregated:
            return "Places readings in a 5 km grid cell. Coarse location keeps the app running in the background so it can keep measuring. Your exact position is not saved with readings."
        case .environmentalSensors:
            return "Barometric pressure (the main weather measurement) and phone motion level."
        case .audioAnomaly:
            return "Loudness from short microphone samples while the app is open. No audio is recorded or saved."
        case .healthSignals:
            return "Reads heart rate, steps, HRV and sleep from Apple Health on your phone and saves only a deviation score."
        case .networkMesh:
            return "Whether you're on Wi-Fi or cellular, and connection quality."
        case .computeDonation:
            return "Battery and charging state. No computing tasks run on your phone yet."
        }
    }
    /// Needed for the app to record anything useful: readings require a grid
    /// cell, and pressure is the core measurement.
    var isRequiredToContribute: Bool {
        self == .locationAggregated || self == .environmentalSensors
    }
}

enum EnvEventType: String, Codable {
    case barometricDrop = "barometric_drop"
    case barometricSpike = "barometric_spike"
    case seismicTremor = "seismic_tremor"
    case acousticImpact = "acoustic_impact"
    case weatherFront = "weather_front"
    var icon: String {
        switch self {
        case .barometricDrop: return "arrow.down.circle"
        case .barometricSpike: return "arrow.up.circle"
        case .seismicTremor: return "waveform.path"
        case .acousticImpact: return "waveform"
        case .weatherFront: return "cloud.bolt.rain"
        }
    }
    var label: String {
        switch self {
        case .barometricDrop: return "Pressure Drop — Storm Incoming"
        case .barometricSpike: return "Pressure Rise — Clearing"
        case .seismicTremor: return "Ground Motion Detected"
        case .acousticImpact: return "High-Energy Acoustic Event"
        case .weatherFront: return "Weather Front Passage"
        }
    }
}

struct EnvReading: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let eventType: EnvEventType
    let magnitude: Double
    let rawValue: Double
    let unit: String
    let gridCell: GridCell
    let confidence: Double
    var formatted: String {
        switch eventType {
        case .seismicTremor: return String(format: "%.4f g", rawValue)
        case .acousticImpact: return String(format: "%.1f dB", rawValue)
        default: return String(format: "%.1f hPa", rawValue)
        }
    }
}
