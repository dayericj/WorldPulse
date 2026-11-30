import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var cm: ConsentManager
    @State private var page = 0
    @State private var sel: [ConsentCategory: Bool] = {
        var d = [ConsentCategory: Bool]()
        ConsentCategory.allCases.forEach { d[$0] = false }
        return d
    }()
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red:0.04,green:0.08,blue:0.22), Color(red:0.01,green:0.04,blue:0.12)],
                startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule()
                            .fill(page == i ? Color.cyan : Color.white.opacity(0.2))
                            .frame(width: page == i ? 24 : 8, height: 8)
                            .animation(.spring(), value: page)
                    }
                }.padding(.top, 60)
                TabView(selection: $page) {
                    WelcomePage().tag(0)
                    HowItWorksPage().tag(1)
                    ConsentPage(sel: $sel).tag(2)
                }.tabViewStyle(.page(indexDisplayMode: .never))
                VStack(spacing: 12) {
                    if page < 2 {
                        Button("Continue") { withAnimation { page += 1 } }
                            .font(.headline).foregroundColor(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 18)
                            .background(Color.cyan).clipShape(RoundedRectangle(cornerRadius: 16))
                    } else {
                        let ok = sel.values.contains(true)
                        Button(action: {
                            sel.forEach { cm.setConsent($1, for: $0) }
                            cm.completeOnboarding()
                        }) {
                            Label("Join WorldPulse", systemImage: "checkmark.shield.fill")
                                .font(.headline).foregroundColor(.black)
                                .frame(maxWidth: .infinity).padding(.vertical, 18)
                                .background(ok ? Color.cyan : Color.gray.opacity(0.4))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }.disabled(!ok)
                        Text("Select at least one sensor")
                            .font(.caption).foregroundColor(.white.opacity(0.4))
                    }
                }.padding(.horizontal, 24).padding(.bottom, 40)
            }
        }
    }
}

struct WelcomePage: View {
    @State private var pulse = false
    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Color.cyan.opacity(0.3 - Double(i)*0.08), lineWidth: 1)
                        .frame(width: CGFloat(80+i*45), height: CGFloat(80+i*45))
                        .scaleEffect(pulse ? 1.2 : 1)
                        .animation(.easeInOut(duration:2).repeatForever(autoreverses:true).delay(Double(i)*0.4), value: pulse)
                }
                Image(systemName: "globe.americas.fill").font(.system(size: 60))
                    .foregroundStyle(LinearGradient(colors: [.cyan,.blue], startPoint:.top, endPoint:.bottom))
            }.onAppear { pulse = true }
            VStack(spacing: 10) {
                Text("WorldPulse").font(.system(size:42, weight:.bold, design:.rounded)).foregroundColor(.white)
                Text("The planet\'s nervous system.\nBuilt from 1.5 billion iPhones.")
                    .font(.title3).foregroundColor(.white.opacity(0.65)).multilineTextAlignment(.center)
            }
            VStack(spacing: 12) {
                FRow(icon: "barometer",          text: "World\'s densest weather network")
                FRow(icon: "waveform.path",       text: "Real-time seismic detection")
                FRow(icon: "heart.text.square",   text: "Pandemic early warning — weeks ahead")
                FRow(icon: "lock.shield.fill",    text: "Privacy-first. Zero PII. Ever.")
            }.padding(.horizontal, 36)
            Spacer()
        }
    }
}
struct FRow: View {
    let icon: String; let text: String
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.title2).foregroundColor(.cyan).frame(width: 32)
            Text(text).foregroundColor(.white.opacity(0.85))
            Spacer()
        }
    }
}

struct HowItWorksPage: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("How It Works").font(.largeTitle.bold()).foregroundColor(.white).padding(.top, 20)
                Text("Every iPhone carries a barometric sensor, accelerometer, microphone, and GPS. WorldPulse routes those anonymous signals into the world\'s densest monitoring network.")
                    .font(.body).foregroundColor(.white.opacity(0.7)).multilineTextAlignment(.center).padding(.horizontal, 24)
                ForEach([
                    ("1","Sense","Barometer, accelerometer, mic, GPS read your environment.","cyan"),
                    ("2","Anonymize","Grid cell + differential privacy. Zero PII leaves device.","blue"),
                    ("3","Aggregate","Joins millions. K-anonymized before upload.","purple"),
                    ("4","Protect","Storms, quakes, outbreaks detected weeks before official systems.","green")
                ], id: \.0) { n,t,d,c in
                    HStack(alignment: .top, spacing: 16) {
                        ZStack {
                            Circle().fill(Color(c).opacity(0.2)).frame(width:40,height:40)
                            Text(n).font(.headline.bold()).foregroundColor(Color(c))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t).font(.headline).foregroundColor(.white)
                            Text(d).font(.subheadline).foregroundColor(.white.opacity(0.65))
                        }
                        Spacer()
                    }.padding(16).background(Color.white.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius:12))
                }.padding(.horizontal, 24)
                Spacer(minLength: 20)
            }
        }
    }
}

struct ConsentPage: View {
    @Binding var sel: [ConsentCategory: Bool]
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 6) {
                    Text("Your Choices").font(.largeTitle.bold()).foregroundColor(.white)
                    Text("Change anytime in Privacy tab").font(.subheadline).foregroundColor(.white.opacity(0.5))
                }.padding(.top, 20)
                HStack(spacing: 12) {
                    Button("All On")  { ConsentCategory.allCases.forEach { sel[$0] = true  } }.buttonStyle(PillBtn(color:.cyan))
                    Button("All Off") { ConsentCategory.allCases.forEach { sel[$0] = false } }.buttonStyle(PillBtn(color:.gray))
                }
                ForEach(ConsentCategory.allCases, id: \.self) { cat in
                    let on = sel[cat] == true
                    HStack(spacing: 14) {
                        Toggle("", isOn: Binding(get: { sel[cat]==true }, set: { sel[cat]=$0 }))
                            .toggleStyle(SwitchToggleStyle(tint: .cyan)).labelsHidden()
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cat.title).font(.subheadline.bold()).foregroundColor(.white)
                            Text(cat.detail).font(.caption).foregroundColor(.white.opacity(0.6)).lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(on ? Color.cyan.opacity(0.1) : Color.white.opacity(0.05))
                    .overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Color.cyan.opacity(0.5):Color.white.opacity(0.1), lineWidth:1))
                    .clipShape(RoundedRectangle(cornerRadius:12))
                    .padding(.horizontal, 20)
                }
                Text("GDPR Art. 6(1)(a) — Explicit Consent").font(.caption2).foregroundColor(.white.opacity(0.35)).padding(.bottom,20)
            }
        }
    }
}
struct PillBtn: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.caption.bold()).foregroundColor(color)
            .padding(.horizontal,16).padding(.vertical,8)
            .background(color.opacity(0.15)).clipShape(Capsule())
            .overlay(Capsule().stroke(color.opacity(0.4),lineWidth:1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}