import SwiftUI
import Combine
import UIKit

struct PrivacyView: View {
    @EnvironmentObject var cm: ConsentManager
    @State private var showDel = false
    @State private var showDeleteReadings = false
    @State private var showExport = false
    @State private var exportURL: URL?
    @State private var exportStatus: String = ""
    @State private var showStatus = false
    @StateObject private var counter = ReadingCounter()

    var body: some View {
        NavigationView {
            ZStack {
                Color(red:0.05, green:0.07, blue:0.15).ignoresSafeArea()
                List {


                    // About WorldPulse
                    Section {
                        VStack(alignment:.leading, spacing:12) {
                            Text("What is WorldPulse?")
                                .font(.title3.bold()).foregroundColor(.white)
                            Text("WorldPulse is a weather research pilot. Your iPhone's barometer measures air pressure in the background, and pressure changes from many phones can show weather moving between official weather stations.")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.75))
                                .lineSpacing(5)
                            Divider().background(Color.white.opacity(0.1))
                            Text("WHAT IT MEASURES")
                                .font(.caption.bold()).foregroundColor(.white.opacity(0.5))
                            Text("Air pressure and phone motion · Network quality · Approximate location (5 km grid). Accuracy is being checked against NOAA weather stations.")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.7))
                                .lineSpacing(5)
                        }.padding(.vertical, 4)
                    }

                    // Zero PII banner
                    Section {
                        HStack(spacing:14) {
                            VStack(alignment:.leading, spacing:4) {
                                Text("Your data stays on your phone")
                                    .font(.headline).foregroundColor(.white)
                                Text("During the pilot nothing is uploaded. Readings are saved on this phone, tagged with a 5 km grid cell and an ID that changes daily. You can export or delete them below.")
                                    .font(.caption).foregroundColor(.white.opacity(0.6))
                            }
                        }.padding(4)
                    }.listRowBackground(Color.green.opacity(0.08))


                    // Sensor Permissions
                    Section("Sensor Permissions") {
                        ForEach(ConsentCategory.pilotCases, id:\.self) { cat in
                            HStack {
                                Toggle("", isOn: Binding(
                                    get: { cm.isConsented(cat) },
                                    set: { cm.setConsent($0, for: cat) }
                                ))
                                .toggleStyle(SwitchToggleStyle(tint:.cyan))
                                .labelsHidden()
                                VStack(alignment:.leading, spacing:2) {
                                    Text(cat.title)
                                        .font(.subheadline).foregroundColor(.white)
                                    Text(cat.detail)
                                        .font(.caption)
                                        .foregroundColor(.white.opacity(0.5))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }.listRowBackground(Color.white.opacity(0.06))

                    // Local Data
                    Section("Your Local Data") {
                        // Reading count row
                        HStack {
                            Image(systemName:"cylinder.split.1x2.fill")
                                .foregroundColor(.cyan).font(.title3)
                            VStack(alignment:.leading, spacing:3) {
                                Text("Sensor readings logged")
                                    .font(.subheadline).foregroundColor(.white)
                                Text("\(counter.count) readings on this device")
                                    .font(.caption).foregroundColor(.white.opacity(0.5))
                            }
                            Spacer()
                            Button(action: refreshCount) {
                                Label("Refresh", systemImage:"arrow.clockwise")
                                    .font(.caption.bold())
                                    .foregroundColor(.cyan)
                            }
                        }

                        // Full technical export
                        Button {
                            exportData(summary: false)
                        } label: {
                            HStack {
                                Image(systemName:"square.and.arrow.up")
                                    .foregroundColor(.cyan)
                                VStack(alignment:.leading, spacing:2) {
                                    Text("Export Full Dataset (CSV)")
                                        .foregroundColor(.cyan)
                                    Text("All fields — for scientific validation")
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.4))
                                }
                                Spacer()
                                if showStatus {
                                    Text(exportStatus)
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.5))
                                }
                            }
                        }

                        // Business summary export
                        Button {
                            exportData(summary: true)
                        } label: {
                            HStack {
                                Image(systemName:"chart.bar.doc.horizontal")
                                    .foregroundColor(.blue)
                                VStack(alignment:.leading, spacing:2) {
                                    Text("Export Summary (CSV)")
                                        .foregroundColor(.blue)
                                    Text("Key fields only")
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.4))
                                }
                                Spacer()
                            }
                        }

// Delete sensor readings only
                        Button(role: .destructive) {
                            showDeleteReadings = true
                        } label: {
                            HStack {
                                Image(systemName:"trash")
                                    .foregroundColor(.red)
                                VStack(alignment:.leading, spacing:2) {
                                    Text("Delete Sensor Readings")
                                        .foregroundColor(.red)
                                    Text("Clears logged data only — keeps all settings")
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.4))
                                }
                                Spacer()
                            }
                        }
                        .confirmationDialog(
                            "Delete all sensor readings?",
                            isPresented: $showDeleteReadings,
                            titleVisibility: .visible
                        ) {
                            Button("Delete Readings", role: .destructive) {
                                deleteReadings()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This will delete all locally logged sensor data. Your settings, consents, and score will not be affected.")
                        }

                                            }.listRowBackground(Color.white.opacity(0.06))

                    // Your Rights
                    Section("Your Rights") {
                        Button(role:.destructive) {
                            showDel = true
                        } label: {
                            Label("Delete All My Data", systemImage:"trash.fill")
                        }
                    }.listRowBackground(Color.white.opacity(0.06))

                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Privacy")
            .onAppear {
                counter.count = directReadingCount()
            }
            .onReceive(Timer.publish(every:5, on:.main, in:.common).autoconnect()) { _ in
                counter.count = directReadingCount()
            }
            .sheet(isPresented: $showExport) {
                if let url = exportURL {
                    ShareSheet(url: url)
                } else {
                    Text("No data to export yet")
                        .padding()
                }
            }
            .confirmationDialog("Delete all data?",
                isPresented: $showDel, titleVisibility:.visible) {
                Button("Delete Everything", role:.destructive) { cm.revokeAll() }
                Button("Cancel", role:.cancel) {}
            }
        }
    }

    private func deleteReadings() {
        guard let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first else { return }
        let dataDir = docs.appendingPathComponent("WorldPulse_Data")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dataDir, includingPropertiesForKeys: nil) else { return }
        var deleted = 0
        for file in files where file.pathExtension == "jsonl" {
            try? FileManager.default.removeItem(at: file)
            deleted += 1
        }
        // Clear the upload outbox too, so deleted readings are never sent.
        Task {
            await ReadingStore.shared.deleteAll()
            await MainActor.run { SensorOrchestrator.shared.storedReadingCount = 0 }
        }
        // Reset counter
        counter.count = 0
        print("WorldPulse: deleted \(deleted) reading files")
    }

    private func refreshCount() {
        let count = directReadingCount()
        // removed: \(count) counter.count=\(counter.count)")
        counter.count = count
        print("WorldPulse refresh: after set counter.count=\(counter.count)")
    }

    private func directReadingCount() -> Int {
        guard let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first else {
                return 0
        }
        let dataDir = docs.appendingPathComponent("WorldPulse_Data")

        try? FileManager.default.createDirectory(
            at: dataDir, withIntermediateDirectories: true)

        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dataDir, includingPropertiesForKeys: nil) else {
                return 0
        }

        let jsonlFiles = files.filter { $0.pathExtension == "jsonl" }

        var count = 0
        for file in jsonlFiles {
            if let text = try? String(contentsOf: file, encoding: .utf8) {
                let lines = text.components(separatedBy:"\n")
                    .filter { !$0.trimmingCharacters(in:.whitespaces).isEmpty }
                count += lines.count
            } else {
            }
        }
        return count
    }

    private func exportData(summary: Bool = false) {
        exportStatus = "Preparing..."
        showStatus = true

        guard let docs = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first else {
            exportStatus = "Error: no documents"
            return
        }

        let dataDir = docs.appendingPathComponent("WorldPulse_Data")

        // Create directory if needed
        try? FileManager.default.createDirectory(
            at: dataDir, withIntermediateDirectories: true)

        // Flush anything still buffered in memory, then export. If nothing has
        // been recorded, say so — never generate placeholder rows (this used
        // to write fake readings with a fixed Palo Alto grid cell).
        Task {
            await SensorOrchestrator.shared.forceFlush()
            let recorded = ((try? FileManager.default.contentsOfDirectory(
                at: dataDir, includingPropertiesForKeys: nil)) ?? [])
                .contains { $0.pathExtension == "jsonl" }
            guard recorded else {
                exportStatus = "No readings recorded yet"
                showStatus = true
                return
            }
            if summary {
                if let url = await UploadService.shared.exportSummaryCSV() {
                    exportURL = url
                    exportStatus = "Summary ready"
                    showStatus = true
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {
                        showExport = true
                    }
                } else {
                    exportStatus = "No readings recorded yet"
                    showStatus = true
                }
            } else {
                writeFullCSV(dataDir: dataDir)
            }
        }
    }

    private func writeFullCSV(dataDir: URL) {
        // Build full CSV
        var csv = [
            "timestamp_utc","timestamp_local","utc_offset",
            "sensor_type","value","confidence",
            "grid_lat","grid_lon","grid_resolution_km",
            "device_id_token","app_version","ios_version",
            "battery_level","is_charging","location_accuracy_m",
            "location_method","privacy_epsilon","anonymization_version",
            "event_triggered","event_type",
            "station_pressure_hpa","sea_level_pressure_hpa","altitude_m",
            "device_model","motion_state",
            "tendency_window_h","tendency_uncertainty_hpa","tendency_samples","tendency_steps",
            "pressure_noise_hpa","thermal_state"
        ].joined(separator:",") + "\n"
        let allFiles = (try? FileManager.default.contentsOfDirectory(
            at: dataDir, includingPropertiesForKeys: nil)) ?? []
        let sortedFiles = allFiles
            .filter { $0.pathExtension == "jsonl" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        var rowCount = 0
        for file in sortedFiles {
            guard let text = try? String(contentsOf: file) else { continue }
            for line in text.components(separatedBy: "\n") {
                guard !line.isEmpty,
                      let data = line.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
                      let ts = json["timestamp"] as? String,
                      let type = json["sensorType"] as? String,
                      let val = json["value"] as? Double,
                      let conf = json["confidence"] as? Double,
                      let cell = json["gridCell"] as? [String:Any],
                      let lat = cell["lat"] as? Int,
                      let lon = cell["lon"] as? Int
                else { continue }
                // Build full row with all pilot fields
                let token    = json["deviceIdToken"] as? String ?? "anonymous"
                let appVer   = json["appVersion"] as? String ?? "1.0"
                let iosVer   = json["iosVersion"] as? String ?? ""
                let battery  = json["batteryLevel"] as? Double ?? -1
                let charging = json["isCharging"] as? Bool ?? false
                let locAcc   = json["locationAccuracyM"] as? Double ?? 500
                let locMethod = json["locationMethod"] as? String ?? "significant"
                let epsilon  = json["privacyEpsilon"] as? Double ?? 1.0
                let anonVer  = json["anonymizationVersion"] as? String ?? "v1"
                let evtTrig  = json["eventTriggered"] as? Bool ?? false
                let evtType  = json["eventType"] as? String ?? ""
                let gridRes  = json["gridResolutionKm"] as? Double ?? 5.0
                let stationP = json["stationPressureHPa"] as? Double ?? 0
                let seaLevelP = json["seaLevelPressureHPa"] as? Double ?? 0
                let altM     = json["altitudeM"] as? Double ?? 0
                let model    = json["deviceModel"] as? String ?? ""
                let motion   = json["motionState"] as? String ?? ""
                let tWin     = json["tendencyWindowHours"] as? Int ?? 0
                let tUnc     = json["tendencyUncertaintyHPa"] as? Double ?? 0
                let tN       = json["tendencySampleCount"] as? Int ?? 0
                let tSteps   = json["tendencyStepCount"] as? Int ?? 0
                let pNoise   = json["pressureNoiseHPa"] as? Double ?? 0
                let thermal  = json["thermalState"] as? String ?? ""

                // Compute local timestamp from UTC
                let localTs2: String
                let utcOff2: String
                let utcFmt = ISO8601DateFormatter()
                utcFmt.formatOptions = [.withInternetDateTime]
                if let date = utcFmt.date(from: ts) {
                    let localFmt = ISO8601DateFormatter()
                    localFmt.formatOptions = [.withInternetDateTime]
                    localFmt.timeZone = TimeZone.current
                    localTs2 = localFmt.string(from: date)
                    let offSecs = TimeZone.current.secondsFromGMT(for: date)
                    utcOff2 = String(format:"%+03d:%02d",
                                     offSecs/3600, abs(offSecs%3600)/60)
                } else {
                    localTs2 = ts; utcOff2 = "+00:00"
                }

                csv += [
                    ts, localTs2, utcOff2, type,
                    String(format:"%.6f", val),
                    String(format:"%.3f", conf),
                    "\(lat)", "\(lon)",
                    String(format:"%.1f", gridRes),
                    csvField(token), csvField(appVer), csvField(iosVer),
                    String(format:"%.2f", battery),
                    charging ? "true" : "false",
                    String(format:"%.0f", locAcc),
                    locMethod,
                    String(format:"%.2f", epsilon),
                    anonVer,
                    evtTrig ? "true" : "false",
                    evtType,
                    stationP > 0 ? String(format:"%.4f", stationP) : "",
                    seaLevelP > 0 ? String(format:"%.4f", seaLevelP) : "",
                    String(format:"%.2f", altM),
                    csvField(model), csvField(motion),
                    "\(tWin)", String(format:"%.4f", tUnc), "\(tN)", "\(tSteps)",
                    String(format:"%.4f", pNoise), csvField(thermal)
                ].joined(separator:",") + "\n"
                rowCount += 1
            }
        }

        // Write CSV
        let csvURL = dataDir.appendingPathComponent("worldpulse_export.csv")
        do {
            try csv.write(to: csvURL, atomically: true, encoding: .utf8)
            exportURL = csvURL
            exportStatus = "\(rowCount) rows"
            counter.count = rowCount
            showStatus = true
            // Small delay then show sheet
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                showExport = true
            }
        } catch {
            exportStatus = "Write error: \(error.localizedDescription)"
        }
    }
}

/// RFC 4180 quoting for CSV fields that may contain commas or quotes
/// (hardware IDs like "iPhone16,2" contain a comma).
func csvField(_ s: String) -> String {
    guard s.contains(",") || s.contains("\"") || s.contains("\n") else { return s }
    return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

// MARK: - ShareSheet
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        // Use NSData for better compatibility on real devices
        let controller: UIActivityViewController
        if (try? Data(contentsOf: url)) != nil {
            controller = UIActivityViewController(
                activityItems: [url],
                applicationActivities: nil)
        } else {
            controller = UIActivityViewController(
                activityItems: [url],
                applicationActivities: nil)
        }
        return controller
    }
    func updateUIViewController(
        _ vc: UIActivityViewController, context: Context) {}
}

// MARK: - ReadingCounter
// ObservableObject ensures UI updates correctly on real device
class ReadingCounter: ObservableObject {
    @Published var count: Int = 0
}

struct AboutRow: View {
    let icon: String; let color: Color; let text: String
    var body: some View {
        HStack(alignment:.top, spacing:12) {
            Image(systemName:icon)
                .foregroundColor(color)
                .font(.subheadline)
                .frame(width:20)
            Text(text)
                .font(.caption)
                .foregroundColor(.white.opacity(0.65))
                .lineSpacing(3)
                .fixedSize(horizontal:false, vertical:true)
        }
    }
}
