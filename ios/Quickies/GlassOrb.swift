import CoreMotion
import SwiftUI

struct GlassOrb: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @State private var motion = CMMotionManager()
    @State private var tilt = CGPoint.zero
    let visible: Bool
    let action: () -> Void

    private var moving: Bool { visible && !reducedMotion && phase == .active && !ProcessInfo.processInfo.isLowPowerModeEnabled }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            action()
        } label: {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { time in
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let ball = CGRect(x: 6, y: 6, width: size.width - 12, height: size.height - 12)
                    let circle = Path(ellipseIn: ball)
                    context.fill(circle, with: .radialGradient(.init(colors: [.white.opacity(0.08), .indigo.opacity(0.52)]),
                                                                 center: center, startRadius: 2, endRadius: 21))
                    context.clip(to: circle)
                    let tick = moving ? time.date.timeIntervalSinceReferenceDate : 0
                    for (index, hue) in [Color.cyan, .purple, .pink, .blue].enumerated() {
                        let shift = sin(tick * 1.45 + Double(index) * 1.45) * 9 + tilt.y * 9
                        var ribbon = Path()
                        ribbon.move(to: CGPoint(x: 0, y: center.y + shift))
                        ribbon.addCurve(to: CGPoint(x: size.width, y: center.y - shift * 0.4),
                            control1: CGPoint(x: 12 + tilt.x * 8, y: center.y - 20 + shift),
                            control2: CGPoint(x: 32, y: center.y + 22 + shift))
                        context.stroke(ribbon, with: .color(hue.opacity(0.55)), lineWidth: 3)
                    }
                    context.fill(circle, with: .radialGradient(.init(colors: [.white.opacity(0.93), .white.opacity(0.06), .clear]),
                        center: CGPoint(x: 16, y: 14), startRadius: 0, endRadius: 17))
                    context.stroke(circle, with: .color(.white.opacity(0.42)), lineWidth: 1)
                }.frame(width: 46, height: 46)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("AI research")
        .onChange(of: moving, initial: true) { _, active in
            if active && motion.isAccelerometerAvailable {
                motion.accelerometerUpdateInterval = 1.0 / 22
                motion.startAccelerometerUpdates(to: .main) { data, _ in
                    if let acceleration = data?.acceleration {
                        tilt.x = tilt.x * 0.85 + acceleration.x * 0.15
                        tilt.y = tilt.y * 0.85 + acceleration.y * 0.15
                    }
                }
            } else { motion.stopAccelerometerUpdates() }
        }.onDisappear { motion.stopAccelerometerUpdates() }
    }
}
