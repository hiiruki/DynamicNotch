import SwiftUI

/// Monoline handwritten "hello", stroked on like the Mac's setup greeting.
struct HelloShape: Shape {
    /// Cubic segments (control 1, control 2, end) in a 210×85 box, baseline at y = 80.
    private static let curves: [CGFloat] = [
        20, 60, 45, 25, 45, 12, 45, 2, 35, 2, 32, 12, 28, 28, 26, 60, 24, 80, // h stem
        28, 60, 38, 45, 48, 45, 58, 45, 58, 55, 56, 65, 54, 75, 56, 82, 64, 80, // h arch
        74, 77, 88, 65, 88, 55, 88, 45, 76, 45, 74, 55, 72, 68, 80, 82, 92, 80, // e
        104, 77, 122, 30, 122, 14, 122, 2, 110, 2, 110, 16, 110, 40, 106, 80, 118, 80, // l
        130, 78, 148, 30, 148, 14, 148, 2, 136, 2, 136, 16, 136, 40, 132, 80, 146, 80, // l
        156, 78, 160, 46, 176, 46, 192, 46, 194, 80, 176, 80, 160, 80, 160, 56, 176, 50, 186, 46, 196, 52, 206, 48 // o
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 5, y: 72))
        for i in stride(from: 0, to: Self.curves.count, by: 6) {
            let c = Self.curves
            path.addCurve(
                to: CGPoint(x: c[i + 4], y: c[i + 5]),
                control1: CGPoint(x: c[i], y: c[i + 1]),
                control2: CGPoint(x: c[i + 2], y: c[i + 3])
            )
        }
        let scale = min(rect.width / 210, rect.height / 85)
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

/// Shown in the island after an install or an update: "hello" writes itself, then Get Started returns to the usual island.
struct IntroView: View {
    let subtitle: String
    let model: NotchModel
    // State spelled out: the macOS 27 SDK makes @State a macro whose plugin the Command Line Tools don't ship.
    private let drawn = State<CGFloat>(initialValue: 0)
    private let revealed = State(initialValue: false)

    var body: some View {
        VStack(spacing: 0) {
            HelloShape()
                .trim(from: 0, to: drawn.wrappedValue)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 0.48, green: 0.72, blue: 1),
                            Color(red: 0.65, green: 0.48, blue: 0.95),
                            Color(red: 0.96, green: 0.56, blue: 0.71)
                        ],
                        startPoint: .leading, endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 200, height: 81)
            Text(subtitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 8)
                .opacity(revealed.wrappedValue ? 1 : 0)
            Button { model.intro = nil } label: {
                Text("Get Started")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
            .opacity(revealed.wrappedValue ? 1 : 0)
        }
        .padding(.top, model.notchSize.height + 10)
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.4)) { drawn.wrappedValue = 1 }
            withAnimation(.easeOut(duration: 0.5).delay(2.1)) { revealed.wrappedValue = true }
        }
    }
}
