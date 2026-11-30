import Foundation
import BackgroundTasks
import CryptoKit

actor UploadService {
    static let shared = UploadService()
    private var token: String
    private let base = "https://api.worldpulse.io/v1"
    init() {
        if let t = UserDefaults.standard.string(forKey: "wp_token") { token = t }
        else {
            let t = SHA256.hash(data: Data(UUID().uuidString.utf8))
                .compactMap { String(format: "%02x", $0) }.joined()
            UserDefaults.standard.set(t, forKey: "wp_token"); token = t
        }
    }
    func upload(_ r: [SensorReading]) async {
        guard !r.isEmpty, let url = URL(string: "\(base)/sensor-data") else { return }
        var req = URLRequest(url: url); req.httpMethod = "POST"
        req.addValue("application/json", forHTTPHeaderField: "Content-Type")
        req.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        req.httpBody = try? e.encode(r)
        _ = try? await URLSession.shared.data(for: req)
    }
    func requestDeletion() async {
        guard let url = URL(string: "\(base)/users/me/data") else { return }
        var req = URLRequest(url: url); req.httpMethod = "DELETE"
        req.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: req)
    }
    func handleBackgroundUpload(task: BGProcessingTask) {
        task.expirationHandler = { task.setTaskCompleted(success: false) }
        task.setTaskCompleted(success: true)
    }
}
// MARK: — Token accessor for SensorOrchestrator
func worldPulseDeviceToken() -> String {
    if let existing = UploadService.readFromKeychain() {
        return existing
    }
    let fresh = SHA256.hash(data: Data(UUID().uuidString.utf8))
        .compactMap { String(format: "%02x", $0) }.joined()
    UploadService.writeToKeychain(fresh)
    return fresh
}
