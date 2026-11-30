import SwiftUI
import BackgroundTasks
import UserNotifications

@main
struct WorldPulseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var cm = ConsentManager()
    @StateObject private var so = SensorOrchestrator()
    @StateObject private var ae = AlertEngine()
    var body: some Scene {
        WindowGroup {
            Group {
                if cm.hasCompletedOnboarding {
                    MainTabView()
                        .environmentObject(cm)
                        .environmentObject(so)
                        .environmentObject(ae)
                        .preferredColorScheme(.dark)
                } else {
                    OnboardingView()
                        .environmentObject(cm)
                        .preferredColorScheme(.dark)
                }
            }
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
        didFinishLaunchingWithOptions l: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "io.worldpulse.upload", using: nil) { task in
            guard let t = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false); return
            }
            Task { await UploadService.shared.handleBackgroundUpload(task: t) }
        }
        return true
    }
}