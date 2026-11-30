import Foundation
import CoreLocation

struct GridCell: Codable, Equatable, Hashable {
    let lat: Int; let lon: Int
    init(_ c: CLLocationCoordinate2D) {
        lat = Int(floor(c.latitude/0.045))
        lon = Int(floor(c.longitude/0.045))
    }
}
struct SensorReading: Identifiable, Codable {
    let id: UUID; let timestamp: Date; let sensorType: String
    let gridCell: GridCell; let value: Double; let confidence: Double
}
struct WPAlert: Identifiable, Codable {
    let id: UUID; let timestamp: Date; let title: String
    let detail: String; let type: String; let severity: String
    let regions: [String]; let deviceCount: Int; let confidence: Double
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
    var title: String {
        switch self {
        case .locationAggregated: return "Location (±5km)"
        case .environmentalSensors: return "Environmental Sensors"
        case .audioAnomaly: return "Audio Anomaly"
        case .healthSignals: return "Health Signals"
        case .networkMesh: return "Mesh Network"
        case .computeDonation: return "Compute Donation"
        }
    }
    var detail: String {
        switch self {
        case .locationAggregated: return "Grid cell only. Exact location never stored."
        case .environmentalSensors: return "Barometric, seismic, weather monitoring."
        case .audioAnomaly: return "Level detection only. No audio recorded."
        case .healthSignals: return "Anonymized aggregate patterns only."
        case .networkMesh: return "Encrypted relay during disasters."
        case .computeDonation: return "Idle CPU while charging on WiFi."
        }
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
    let id: UUID; let timestamp: Date; let eventType: EnvEventType
    let magnitude: Double; let rawValue: Double; let unit: String
    let gridCell: GridCell; let confidence: Double
    var formatted: String {
        switch eventType {
        case .seismicTremor: return String(format: "%.4f g", rawValue)
        case .acousticImpact: return String(format: "%.1f dB", rawValue)
        default: return String(format: "%.1f hPa", rawValue)
        }
    }
}