import SwiftUI
import BackgroundTasks
import UserNotifications
import Combine

@main
struct WorldPulseApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var cm = ConsentManager()
    @StateObject private var so = SensorOrchestrator.shared
    @StateObject private var ae = AlertEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if cm.hasCompletedOnboarding {
                    MainTabView()
                        .environmentObject(cm)
                        .environmentObject(so)
                        .environmentObject(ae)
                        .environmentObject(EnvironmentalMonitor.shared)
                        .preferredColorScheme(.dark)
                        .onAppear {
                            so.startAll(consents: cm.consents)
                            #if targetEnvironment(simulator)
                            SimulatorSensorFeed.shared.start(orchestrator: so)
                            #endif
                        }
                        .onChange(of: cm.consents) { _ in
                            so.startAll(consents: cm.consents)
                        }
                        .onReceive(
                            // Presence/network/compute heartbeat. Was every 30 s
                            // (360 filler readings/hour); 5 min is plenty.
                            Timer.publish(every:300, on:.main, in:.common)
                                .autoconnect()
                        ) { _ in
                            so.heartbeat()
                        }
                } else {
                    OnboardingView()
                        .environmentObject(cm)
                        .preferredColorScheme(.dark)
                }
            }
        }
        // applicationDidEnterBackground is not delivered under the SwiftUI
        // scene lifecycle, so backgrounding is handled here instead.
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .background:
                so.enterBackground()
                appDelegate.scheduleAppRefresh()
                appDelegate.scheduleBackgroundUpload()
                Task { await so.forceFlush() }
            case .active:
                so.enterForeground()
            default:
                break
            }
        }
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions l: [UIApplication.LaunchOptionsKey:Any]? = nil
    ) -> Bool {

        UNUserNotificationCenter.current()
            .requestAuthorization(options:[.alert,.sound,.badge]) { _,_ in }

        // Register background processing task — runs when charging + idle
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "io.worldpulse.upload",
            using: nil
        ) { task in
            guard let t = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            UploadService.shared.handleBackgroundUpload(task: t)
        }

        // Register background fetch task — iOS schedules every 15+ min
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "io.worldpulse.fetch",
            using: nil
        ) { task in
            task.expirationHandler = { task.setTaskCompleted(success: false) }
            Task { @MainActor in
                SensorOrchestrator.shared.heartbeat()
                await SensorOrchestrator.shared.forceFlush()
                task.setTaskCompleted(success: true)
                self.scheduleAppRefresh()
            }
        }

        UIDevice.current.isBatteryMonitoringEnabled = true

        // Schedule first background fetch
        scheduleAppRefresh()
        scheduleBackgroundUpload()

        return true
    }

    func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(
            identifier: "io.worldpulse.fetch")
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    func scheduleBackgroundUpload() {
        let request = BGProcessingTaskRequest(
            identifier: "io.worldpulse.upload")
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
