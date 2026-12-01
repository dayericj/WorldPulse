
import SwiftUI
struct OnboardingView: View {
    @EnvironmentObject var cm: ConsentManager
    @State private var page = 0
    @State private var sel: [ConsentCategory: Bool] = {
        var d = [ConsentCategory:Bool](); ConsentCategory.allCases.forEach { d[$0]=false }; return d
    }()
    var body: some View {
        ZStack {
            LinearGradient(colors:[Color(red:0.04,green:0.08,blue:0.22),Color(red:0.01,green:0.04,blue:0.12)],
                startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
            VStack(spacing:0) {
                HStack(spacing:8) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(page==i ? Color.cyan:Color.white.opacity(0.2))
                            .frame(width:page==i ? 24:8,height:8).animation(.spring(),value:page)
                    }
                }.padding(.top,60)
                TabView(selection:$page) {
                    WelcomePage().tag(0); HowItWorksPage().tag(1); ConsentPage(sel:$sel).tag(2)
                }.tabViewStyle(.page(indexDisplayMode:.never))
                VStack(spacing:12) {
                    if page < 2 {
                        Button("Continue"){withAnimation{page+=1}}.font(.headline).foregroundColor(.black)
                            .frame(maxWidth:.infinity).padding(.vertical,18).background(Color.cyan)
                            .clipShape(RoundedRectangle(cornerRadius:16))
                    } else {
                        let ok = ConsentCategory.allCases
                            .filter(\.isRequiredToContribute)
                            .allSatisfy { sel[$0] == true }
                        Button(action:{sel.forEach{cm.setConsent($1,for:$0)};cm.completeOnboarding()}){
                            Label("Join WorldPulse",systemImage:"checkmark.shield.fill").font(.headline)
                                .foregroundColor(.black).frame(maxWidth:.infinity).padding(.vertical,18)
                                .background(ok ? Color.cyan:Color.gray.opacity(0.4))
                                .clipShape(RoundedRectangle(cornerRadius:16))
                        }.disabled(!ok)
                        Text("Approximate Location and Air Pressure are needed to contribute")
                            .font(.caption).foregroundColor(.white.opacity(0.4))
                            .multilineTextAlignment(.center)
                    }
                }.padding(.horizontal,24).padding(.bottom,40)
            }
        }
    }
}
struct WelcomePage: View {
    @State private var pulse = false
    var body: some View {
        VStack(spacing:28) {
            Spacer()
            ZStack {
                ForEach(0..<3,id:\.self){i in Circle().stroke(Color.cyan.opacity(0.3-Double(i)*0.08),lineWidth:1)
                    .frame(width:CGFloat(80+i*45),height:CGFloat(80+i*45)).scaleEffect(pulse ? 1.2:1)
                    .animation(.easeInOut(duration:2).repeatForever(autoreverses:true).delay(Double(i)*0.4),value:pulse)}
                Image(systemName:"globe.americas.fill").font(.system(size:60))
                    .foregroundStyle(LinearGradient(colors:[.cyan,.blue],startPoint:.top,endPoint:.bottom))
            }.onAppear{pulse=true}
            VStack(spacing:10) {
                Text("WorldPulse Unified").font(.system(size:36,weight:.bold,design:.rounded)).foregroundColor(.white)
                Text("Your iPhone is already a sensor.").font(.title3.bold()).foregroundColor(.white)
                Text("WorldPulse puts it to work.").font(.title3).foregroundColor(.white.opacity(0.65))
            }
            VStack(spacing:12) {
                FRow(icon:"barometer",text:"Measures air pressure for weather research")
                FRow(icon:"square.grid.3x3",text:"Readings placed in a 5 km grid, not your address")
                FRow(icon:"lock.shield.fill",text:"No audio recorded. Data stays on your phone during the pilot.")
                FRow(icon:"flask",text:PilotConfig.statusLine)
            }.padding(.horizontal,36)
            Spacer()
        }
    }
}
struct FRow: View {
    let icon:String; let text:String
    var body: some View {
        HStack(spacing:16){Image(systemName:icon).font(.title2).foregroundColor(.cyan).frame(width:32)
            Text(text).foregroundColor(.white.opacity(0.85));Spacer()}
    }
}
struct HowItWorksPage: View {
    var body: some View {
        ScrollView { VStack(spacing:20) {
            Text("You contribute anonymously.").font(.largeTitle.bold()).foregroundColor(.white)
                .multilineTextAlignment(.center).padding(.top,20).padding(.horizontal,24)
            Text("Your phone's barometer measures air pressure. Many phones together can show weather changes between official weather stations.")
                .font(.body).foregroundColor(.white.opacity(0.7)).multilineTextAlignment(.center).padding(.horizontal,24)
            VStack(spacing:12) {
                EventTypeRow(icon:"cloud.bolt.rain.fill", color:.blue,
                    title:"Storms & Weather Fronts",
                    detail:"Pressure changes measured by many phones can help researchers track fronts and storms in more detail.")
                EventTypeRow(icon:"checkmark.seal", color:.green,
                    title:"Research Pilot",
                    detail:"WorldPulse is in an early research pilot. Readings are compared against official NOAA weather stations to measure accuracy.")
                EventTypeRow(icon:"heart.text.square.fill", color:.red,
                    title:"Health Signals (optional, experimental)",
                    detail:"If you opt in, a deviation score is computed on your phone from Apple Health data. It is not used for weather research.")
            }.padding(.horizontal,24)
            Spacer(minLength:20)
        }}
    }
}

struct EventTypeRow: View {
    let icon: String; let color: Color; let title: String; let detail: String
    var body: some View {
        HStack(alignment:.top, spacing:16) {
            ZStack {
                Circle().fill(color.opacity(0.2)).frame(width:48,height:48)
                Image(systemName:icon).foregroundColor(color).font(.title3)
            }
            VStack(alignment:.leading, spacing:4) {
                Text(title).font(.headline).foregroundColor(.white)
                Text(detail).font(.subheadline).foregroundColor(.white.opacity(0.65)).lineSpacing(2)
            }
            Spacer()
        }.padding(16).background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius:12))
    }
}
struct ConsentPage: View {
    @Binding var sel: [ConsentCategory:Bool]
    var body: some View {
        ScrollView { VStack(spacing:14) {
            VStack(spacing:10) {
                Text("Your data stays private.").font(.largeTitle.bold()).foregroundColor(.white)
                    .multilineTextAlignment(.center)
                HStack(spacing:8) {
                    Image(systemName:"mappin.slash").foregroundColor(.green)
                    Text("Grid cell · not your address")
                        .font(.caption).foregroundColor(.green)
                }
                .padding(.horizontal,12).padding(.vertical,6)
                .background(Color.green.opacity(0.1))
                .clipShape(Capsule())
                Text("Choose what your phone contributes. Change anytime in the Privacy tab.")
                    .font(.subheadline).foregroundColor(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
            }.padding(.top,20)
            HStack(spacing:12){
                Button("All On"){ConsentCategory.allCases.forEach{sel[$0]=true}}.buttonStyle(PillBtn(color:.cyan))
                Button("All Off"){ConsentCategory.allCases.forEach{sel[$0]=false}}.buttonStyle(PillBtn(color:.gray))
            }
            ForEach(ConsentCategory.allCases,id:\.self){cat in
                let on = sel[cat]==true
                HStack(spacing:14){
                    Toggle("",isOn:Binding(get:{sel[cat]==true},set:{sel[cat]=$0}))
                        .toggleStyle(SwitchToggleStyle(tint:.cyan)).labelsHidden()
                    VStack(alignment:.leading,spacing:3){
                        HStack(spacing:6) {
                            Text(cat.title).font(.subheadline.bold()).foregroundColor(.white)
                            if cat.isRequiredToContribute {
                                Text("REQUIRED").font(.system(size:9,weight:.heavy))
                                    .foregroundColor(.cyan)
                                    .padding(.horizontal,5).padding(.vertical,2)
                                    .overlay(Capsule().stroke(Color.cyan.opacity(0.6),lineWidth:1))
                            }
                        }
                        Text(cat.detail).font(.caption).foregroundColor(.white.opacity(0.6))
                            .fixedSize(horizontal:false, vertical:true)}
                    Spacer()
                }.padding(14).background(on ? Color.cyan.opacity(0.1):Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(on ? Color.cyan.opacity(0.5):Color.white.opacity(0.1),lineWidth:1))
                .clipShape(RoundedRectangle(cornerRadius:12)).padding(.horizontal,20)
            }
            Text("GDPR Art. 6(1)(a) - Explicit Consent").font(.caption2).foregroundColor(.white.opacity(0.35)).padding(.bottom,20)
        }}
    }
}
struct PillBtn: ButtonStyle {
    let color:Color
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.caption.bold()).foregroundColor(color).padding(.horizontal,16).padding(.vertical,8)
            .background(color.opacity(0.15)).clipShape(Capsule()).overlay(Capsule().stroke(color.opacity(0.4),lineWidth:1))
            .opacity(configuration.isPressed ? 0.7:1)
    }
}
