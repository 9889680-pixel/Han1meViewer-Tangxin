import SwiftUI
import Combine

/// 启动封面：模仿糖心网站打开时的加载页，展示品牌 Logo 与加载进度。
struct SplashScreenView: View {
    @State private var appeared = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.07, green: 0.03, blue: 0.15),
                    Color(red: 0.19, green: 0.04, blue: 0.22),
                    Color(red: 0.26, green: 0.04, blue: 0.13)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(Color(red: 0.46, green: 0.0, blue: 0.90).opacity(0.26))
                .frame(width: 320, height: 320)
                .blur(radius: 90)
                .offset(x: -90, y: -220)

            Circle()
                .fill(Color(red: 1.0, green: 0.0, blue: 0.4).opacity(0.18))
                .frame(width: 300, height: 300)
                .blur(radius: 100)
                .offset(x: 110, y: 240)

            VStack(spacing: 16) {
                Spacer()

                Image("BrandLogo")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 112, height: 112)
                    .shadow(color: .black.opacity(0.35), radius: 24, x: 0, y: 12)
                    .scaleEffect(appeared ? 1 : 0.86)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 6) {
                    Text("糖心")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("糖心 VLOG")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .tracking(3)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .opacity(appeared ? 1 : 0)

                Spacer()

                VStack(spacing: 10) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(width: 140, height: 4)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.98, green: 0.0, blue: 0.64),
                                        Color(red: 0.99, green: 0.55, blue: 0.04)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: appeared ? 140 : 20, height: 4)
                            .animation(.easeInOut(duration: 1.25), value: appeared)
                    }
                    Text("正在进入糖心…")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.bottom, 54)
                .opacity(appeared ? 1 : 0)
            }
            .padding(.horizontal, 32)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
                appeared = true
            }
        }
    }
}


/// Tracks first-screen readiness so the launch cover stays up until the home
/// feed has either loaded or failed, instead of flashing the blank loading UI.
@MainActor
final class AppLaunchState: ObservableObject {
    static let shared = AppLaunchState()
    @Published private(set) var isHomeReady = false

    private init() {}

    func markHomeReady() {
        guard !isHomeReady else { return }
        isHomeReady = true
    }
}
