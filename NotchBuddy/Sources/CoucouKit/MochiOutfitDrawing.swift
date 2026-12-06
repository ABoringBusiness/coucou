import SwiftUI
import CoreGraphics

private let kVIEW_TILT: CGFloat = -0.30
private let kEYE_W: CGFloat = 0.25
private let kEYE_H: CGFloat = 0.27
private let kEYE_SP: CGFloat = 0.37
private let kEYE_P: CGFloat = -0.12

struct MochiH {
    let R, rx, ry: CGFloat
    let yaw, pitch: CGFloat
    let view: CGFloat
    let physDx, physDy: CGFloat
    let roll: CGFloat

    init(
        R: CGFloat,
        yaw: CGFloat = 0,
        pitch: CGFloat = 0,
        physDx: CGFloat = 0,
        physDy: CGFloat = 0,
        roll: CGFloat = 0
    ) {
        self.R = R
        self.rx = R * 1.14
        self.ry = R * 0.88
        self.yaw = yaw
        self.pitch = pitch
        self.view = kVIEW_TILT
        self.physDx = physDx
        self.physDy = physDy
        self.roll = roll
    }
}

struct EyeFrame {
    let sd: CGFloat
    let x, y: CGFloat
    let fx, fy: CGFloat
    let visible: Bool
    let w, h: CGFloat
}

func mEyeFrames(_ H: MochiH) -> [EyeFrame] {
    var out: [EyeFrame] = []
    for sdD: Double in [-1.0, 1.0] {
        let sd = CGFloat(sdD)
        let eyeYaw = sd * kEYE_SP + H.yaw
        let eyePitch = kEYE_P + H.pitch
        let cp = cos(eyePitch)
        let visible = cos(eyeYaw) * cp > 0.04
        out.append(EyeFrame(
            sd: sd,
            x: sin(eyeYaw) * cp * H.rx,
            y: -sin(eyePitch) * H.ry,
            fx: max(0.18, cos(eyeYaw)),
            fy: max(0.18, cp),
            visible: visible,
            w: H.R * kEYE_W,
            h: H.R * kEYE_H
        ))
    }
    return out
}

func mochiEyePositions(yaw: CGFloat, pitch: CGFloat, rx: CGFloat, ry: CGFloat)
    -> [(ex: CGFloat, ey: CGFloat, fx: CGFloat, fy: CGFloat)] {
    let H = MochiH(R: rx / 1.14, yaw: yaw, pitch: pitch)
    return mEyeFrames(H).filter { $0.visible }.map { (ex: $0.x, ey: $0.y, fx: $0.fx, fy: $0.fy) }
}

func mochiOutfitPath(_ rx: CGFloat, _ ry: CGFloat) -> Path {
    Path(roundedRect: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2),
         cornerRadius: min(rx, ry) * 0.52,
         style: .continuous)
}

func outfitBodyTransform(
    context: GraphicsContext,
    cx: CGFloat,
    cy: CGFloat,
    tilt: CGFloat,
    sx: CGFloat,
    sy: CGFloat
) -> GraphicsContext {
    var ctx = context
    ctx.translateBy(x: cx, y: cy)
    if tilt != 0 { ctx.rotate(by: .radians(tilt)) }
    ctx.scaleBy(x: sx, y: sy)
    return ctx
}

func drawOutfitFrontStatic(
    context: GraphicsContext,
    outfit: Outfit,
    H: MochiH,
    cx: CGFloat,
    cy: CGFloat,
    tilt: CGFloat = 0,
    sx: CGFloat = 1,
    sy: CGFloat = 1,
    roll: CGFloat = 0,
    morph: CGFloat = 0,
    isMini: Bool = false,
    presence: CGFloat = 1,
    rollTurns: CGFloat = 0
) {
}

func drawOutfitBehindStatic(
    context: GraphicsContext,
    outfit: Outfit,
    H: MochiH,
    cx: CGFloat,
    cy: CGFloat,
    tilt: CGFloat = 0,
    sx: CGFloat = 1,
    sy: CGFloat = 1,
    roll: CGFloat = 0,
    morph: CGFloat = 0,
    isMini: Bool = false,
    presence: CGFloat = 1,
    rollTurns: CGFloat = 0
) {
}
