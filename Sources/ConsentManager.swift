
import Foundation
import Combine

@MainActor
class ConsentManager: ObservableObject {
    @Published var consents: [ConsentCategory: Bool] = [:]
    @Published var hasCompletedOnboarding = false
    private let key = "wp_consents_v1"
    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let dec = try? JSONDecoder().decode([String:Bool].self, from: d) {
            consents = Dictionary(uniqueKeysWithValues: dec.compactMap { k,v in
                ConsentCategory(rawValue: k).map { ($0, v) }
            })
        } else {
            // First launch — everything off until the user opts in during
            // onboarding (or later in the Privacy tab).
            consents = Dictionary(uniqueKeysWithValues:
                ConsentCategory.allCases.map { ($0, false) })
            save()
        }
        hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "wp_onboarded")
    }
    func setConsent(_ v: Bool, for c: ConsentCategory) { consents[c] = v; save() }
    func completeOnboarding() {
        hasCompletedOnboarding = true
        UserDefaults.standard.set(true, forKey: "wp_onboarded")
        save()
    }
    func revokeAll() {
        consents = [:]; hasCompletedOnboarding = false
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: "wp_onboarded")
        Task { await UploadService.shared.requestDeletion() }
    }
    func isConsented(_ c: ConsentCategory) -> Bool { consents[c] == true }
    private func save() {
        let r = Dictionary(uniqueKeysWithValues: consents.map { ($0.key.rawValue, $0.value) })
        if let d = try? JSONEncoder().encode(r) { UserDefaults.standard.set(d, forKey: key) }
    }
}
