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
    var deviceModel: String = ""        // hardware identifier, e.g. "iPhone15,3"
    var motionState: String = "unknown" // CMMotionActivity at record time, e.g. "stationary/high"
    // pressure_tendency readings only (value = pressure change in hPa)
    var tendencyWindowHours: Int = 0
    var tendencyUncertaintyHPa: Double = 0.0
    var tendencySampleCount: Int = 0
    var tendencyStepCount: Int = 0
    var pressureNoiseHPa: Double = 0.0   // barometric only: measured scatter (hPa); -1 = unknown
    var thermalState: String = ""        // ProcessInfo thermal state: nominal/fair/serious/critical

    // Explicit CodingKeys ensures ALL fields are encoded/decoded.
    // NOTE: the four pressure/altitude fields were missing from this list until
    // v1.1.0 build 5, so earlier archived readings never stored them — only
    // `value` (sea-level pressure / 1100) survived.
    enum CodingKeys: String, CodingKey {
        case id, timestamp, sensorType, gridCell, value, confidence
        case gridResolutionKm, deviceIdToken, appVersion, iosVersion
        case batteryLevel, isCharging, locationAccuracyM, locationMethod
        case privacyEpsilon, anonymizationVersion, eventTriggered, eventType
        case localTimestamp, utcOffset
        case altitudeM, altitudeOffsetHPa, stationPressureHPa, seaLevelPressureHPa
        case deviceModel, motionState
        case tendencyWindowHours, tendencyUncertaintyHPa, tendencySampleCount, tendencyStepCount
        case pressureNoiseHPa, thermalState
    }
}

// Tolerant decoding: optional fields fall back to defaults when absent, so
// readings archived by older builds (missing newer keys) still load.
// Declared in an extension to keep the memberwise initializer.
extension SensorReading {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id         = try c.decode(UUID.self, forKey: .id)
        timestamp  = try c.decode(Date.self, forKey: .timestamp)
        sensorType = try c.decode(String.self, forKey: .sensorType)
        gridCell   = try c.decode(GridCell.self, forKey: .gridCell)
        value      = try c.decode(Double.self, forKey: .value)
        confidence = try c.decode(Double.self, forKey: .confidence)
        gridResolutionKm     = try c.decodeIfPresent(Double.self, forKey: .gridResolutionKm) ?? 5.0
        deviceIdToken        = try c.decodeIfPresent(String.self, forKey: .deviceIdToken) ?? ""
        appVersion           = try c.decodeIfPresent(String.self, forKey: .appVersion) ?? "1.0"
        iosVersion           = try c.decodeIfPresent(String.self, forKey: .iosVersion) ?? ""
        batteryLevel         = try c.decodeIfPresent(Double.self, forKey: .batteryLevel) ?? -1.0
        isCharging           = try c.decodeIfPresent(Bool.self, forKey: .isCharging) ?? false
        locationAccuracyM    = try c.decodeIfPresent(Double.self, forKey: .locationAccuracyM) ?? 500.0
        locationMethod       = try c.decodeIfPresent(String.self, forKey: .locationMethod) ?? "significant"
        privacyEpsilon       = try c.decodeIfPresent(Double.self, forKey: .privacyEpsilon) ?? 1.0
        anonymizationVersion = try c.decodeIfPresent(String.self, forKey: .anonymizationVersion) ?? "v1"
        altitudeM            = try c.decodeIfPresent(Double.self, forKey: .altitudeM) ?? 0.0
        altitudeOffsetHPa    = try c.decodeIfPresent(Double.self, forKey: .altitudeOffsetHPa) ?? 0.0
        stationPressureHPa   = try c.decodeIfPresent(Double.self, forKey: .stationPressureHPa) ?? 0.0
        seaLevelPressureHPa  = try c.decodeIfPresent(Double.self, forKey: .seaLevelPressureHPa) ?? 0.0
        eventTriggered       = try c.decodeIfPresent(Bool.self, forKey: .eventTriggered) ?? false
        eventType            = try c.decodeIfPresent(String.self, forKey: .eventType) ?? ""
        localTimestamp       = try c.decodeIfPresent(String.self, forKey: .localTimestamp) ?? ""
        utcOffset            = try c.decodeIfPresent(String.self, forKey: .utcOffset) ?? ""
        deviceModel          = try c.decodeIfPresent(String.self, forKey: .deviceModel) ?? ""
        motionState          = try c.decodeIfPresent(String.self, forKey: .motionState) ?? "unknown"
        tendencyWindowHours    = try c.decodeIfPresent(Int.self, forKey: .tendencyWindowHours) ?? 0
        tendencyUncertaintyHPa = try c.decodeIfPresent(Double.self, forKey: .tendencyUncertaintyHPa) ?? 0.0
        tendencySampleCount    = try c.decodeIfPresent(Int.self, forKey: .tendencySampleCount) ?? 0
        tendencyStepCount      = try c.decodeIfPresent(Int.self, forKey: .tendencyStepCount) ?? 0
        pressureNoiseHPa       = try c.decodeIfPresent(Double.self, forKey: .pressureNoiseHPa) ?? 0.0
        thermalState           = try c.decodeIfPresent(String.self, forKey: .thermalState) ?? ""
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

    /// Categories offered in the pressure pilot. Others (sound, health,
    /// device availability) are switched off and hidden, even if a user
    /// consented in an earlier build. Code stays until moved to a branch.
    var isOfferedInPilot: Bool {
        switch self {
        case .locationAggregated, .environmentalSensors, .networkMesh: return true
        case .audioAnomaly, .healthSignals, .computeDonation: return false
        }
    }

    static var pilotCases: [ConsentCategory] { allCases.filter(\.isOfferedInPilot) }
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
