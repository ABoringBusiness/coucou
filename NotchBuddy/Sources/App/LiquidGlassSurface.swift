import AppKit
import SwiftUI

struct LiquidGlassBackdropView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var vibrantDark: Bool = true

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        view.appearance = NSAppearance(named: vibrantDark ? .vibrantDark : .vibrantLight)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        let targetName: NSAppearance.Name = vibrantDark ? .vibrantDark : .vibrantLight
        if nsView.appearance?.name != targetName {
            nsView.appearance = NSAppearance(named: targetName)
        }
    }
}

struct LiquidGlassSurfaceFill<S: InsettableShape>: View {
    let shape: S
    var tintOpacity: Double = 0.24
    var elevated: Bool = false

    var body: some View {
        ZStack {
            LiquidGlassBackdropView(material: elevated ? .popover : .hudWindow, vibrantDark: true)
            LinearGradient(
                stops: [
                    .init(color: Color(red: 130 / 255, green: 205 / 255, blue: 255 / 255).opacity(0.13), location: 0.0),
                    .init(color: Color(red: 12 / 255, green: 16 / 255, blue: 24 / 255).opacity(tintOpacity), location: 0.48),
                    .init(color: Color(red: 255 / 255, green: 158 / 255, blue: 196 / 255).opacity(0.09), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [
                    Color.white.opacity(elevated ? 0.14 : 0.10),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 1,
                endRadius: elevated ? 180 : 96
            )
        }
        .clipShape(shape)
    }
}

struct LiquidGlassBezelOverlay<S: InsettableShape>: View {
    let shape: S
    var prominent: Bool = false

    var body: some View {
        ZStack {
            shape
                .inset(by: 0.35)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 96 / 255, green: 195 / 255, blue: 255 / 255).opacity(prominent ? 0.46 : 0.34),
                            Color.clear,
                            Color(red: 255 / 255, green: 132 / 255, blue: 182 / 255).opacity(prominent ? 0.34 : 0.24)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: prominent ? 1.35 : 1.1
                )

            shape
                .inset(by: 0.5)
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(prominent ? 0.72 : 0.58), location: 0.0),
                            .init(color: Color.white.opacity(0.16), location: 0.34),
                            .init(color: Color.white.opacity(0.05), location: 0.66),
                            .init(color: Color.white.opacity(prominent ? 0.30 : 0.22), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.95
                )

            shape
                .inset(by: 1.35)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(0.18),
                            Color.clear,
                            Color.white.opacity(0.10)
                        ],
                        startPoint: .bottom,
                        endPoint: .top
                    ),
                    lineWidth: 0.75
                )
        }
        .allowsHitTesting(false)
    }
}

struct LiquidGlassLensTile: View {
    var cornerRadius: CGFloat = 6
    var active: Bool = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(active ? 0.22 : 0.14),
                        Color(red: 145 / 255, green: 215 / 255, blue: 255 / 255).opacity(active ? 0.12 : 0.07),
                        Color.white.opacity(active ? 0.08 : 0.04)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(active ? 0.54 : 0.34),
                        Color(red: 120 / 255, green: 205 / 255, blue: 255 / 255).opacity(0.22),
                        Color.white.opacity(0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.9
            )
        }
        .allowsHitTesting(false)
    }
}

struct LiquidGlassMetaballNeck: View {
    var vertical: Bool = false
    var wide: Bool = false

    var body: some View {
        let span: CGFloat = wide ? 34 : 22
        let bridge: CGFloat = 10
        Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            var path = Path()
            if vertical {
                let midY = size.height * 0.5
                let topHalf = span * 0.5
                let waistHalf = span * 0.24
                path.move(to: CGPoint(x: 0, y: midY - topHalf))
                path.addQuadCurve(
                    to: CGPoint(x: size.width, y: midY - topHalf),
                    control: CGPoint(x: size.width * 0.5, y: midY - waistHalf)
                )
                path.addLine(to: CGPoint(x: size.width, y: midY + topHalf))
                path.addQuadCurve(
                    to: CGPoint(x: 0, y: midY + topHalf),
                    control: CGPoint(x: size.width * 0.5, y: midY + waistHalf)
                )
                path.closeSubpath()
            } else {
                let midX = size.width * 0.5
                let outerHalf = span * 0.5
                let waistHalf = span * 0.24
                path.move(to: CGPoint(x: midX - outerHalf, y: 0))
                path.addQuadCurve(
                    to: CGPoint(x: midX - outerHalf, y: size.height),
                    control: CGPoint(x: midX - waistHalf, y: size.height * 0.5)
                )
                path.addLine(to: CGPoint(x: midX + outerHalf, y: size.height))
                path.addQuadCurve(
                    to: CGPoint(x: midX + outerHalf, y: 0),
                    control: CGPoint(x: midX + waistHalf, y: size.height * 0.5)
                )
                path.closeSubpath()
            }

            context.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 150 / 255, green: 215 / 255, blue: 255 / 255).opacity(0.28),
                        Color.white.opacity(0.22),
                        Color(red: 255 / 255, green: 165 / 255, blue: 205 / 255).opacity(0.22)
                    ]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: size.height)
                )
            )
            context.stroke(
                path,
                with: .color(Color.white.opacity(0.36)),
                lineWidth: 0.75
            )
        }
        .frame(width: vertical ? bridge : span, height: vertical ? span : bridge)
        .allowsHitTesting(false)
    }
}
