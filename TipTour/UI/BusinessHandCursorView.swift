//
//  BusinessHandCursorView.swift
//  TipTour
//
//  Business Hand mode: a photo of a hand in a suit sleeve replaces the
//  blue arrow. It floats next to the cursor, spins dramatically on its
//  way to a target, and jabs the target with its fingertip.
//
//  The whole view is positioned, rotated and scaled around the fingertip,
//  so callers only ever say where the fingertip goes.
//

import SwiftUI

struct BusinessHandCursorView: View {
    /// Where the fingertip sits in `BusinessHandPointer.png` (530×1100,
    /// cropped tight around the hand; the sleeve fades out bottom-left).
    static let fingertipAnchorInImage = UnitPoint(x: 0.935, y: 0.004)
    static let imageWidthToHeightRatio: CGFloat = 530.0 / 1100.0
    /// Height of the hand at scale 1.0, when it is pointing at a target.
    static let pointingHeightInPoints: CGFloat = 320
    /// Smaller hand that floats beside the cursor between pointings.
    static let followingCursorScale: CGFloat = 0.4

    let fingertipPosition: CGPoint
    /// 0° points the finger straight up; positive turns clockwise.
    let rotationDegrees: Double
    let scale: CGFloat
    let opacity: Double
    /// While an AI is looking at the screen, the finger wags impatiently.
    let isWaitingForAnswer: Bool

    @State private var isFloatingUp = false
    @State private var isWaggingRight = false

    var body: some View {
        let handHeight = Self.pointingHeightInPoints
        let handWidth = handHeight * Self.imageWidthToHeightRatio
        let fingertipOffsetFromFrameCenter = CGSize(
            width: (Self.fingertipAnchorInImage.x - 0.5) * handWidth,
            height: (Self.fingertipAnchorInImage.y - 0.5) * handHeight
        )

        Image("BusinessHandPointer")
            .resizable()
            .interpolation(.high)
            .frame(width: handWidth, height: handHeight)
            .shadow(color: Color.black.opacity(0.35), radius: 12, x: 6, y: 10)
            // Bobbing along the finger's own axis reads as a slow, smug poke.
            .offset(y: isFloatingUp ? -5 : 5)
            .animation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true), value: isFloatingUp)
            // The wag pivots at the wrist so the fingertip does the moving.
            .rotationEffect(.degrees(isWaggingRight ? 9 : (isWaitingForAnswer ? -9 : 0)), anchor: UnitPoint(x: 0.6, y: 0.62))
            .animation(
                isWaitingForAnswer
                    ? .easeInOut(duration: 0.17).repeatForever(autoreverses: true)
                    : .easeOut(duration: 0.2),
                value: isWaggingRight
            )
            .rotationEffect(.degrees(rotationDegrees), anchor: Self.fingertipAnchorInImage)
            .scaleEffect(scale, anchor: Self.fingertipAnchorInImage)
            .opacity(opacity)
            // Rotation and scale keep the fingertip fixed, so placing the
            // unrotated frame by its fingertip offset puts the tip exactly
            // on `fingertipPosition`.
            .position(
                x: fingertipPosition.x - fingertipOffsetFromFrameCenter.width,
                y: fingertipPosition.y - fingertipOffsetFromFrameCenter.height
            )
            .allowsHitTesting(false)
            .onAppear {
                isFloatingUp = true
                isWaggingRight = isWaitingForAnswer
            }
            .onChange(of: isWaitingForAnswer) { _, isNowWaiting in
                isWaggingRight = isNowWaiting
            }
    }

    /// Rotation that makes the finger point along a screen-space direction
    /// (SwiftUI coordinates, y down). The finger points up at 0°.
    static func rotationDegrees(pointingAlong direction: CGVector) -> Double {
        atan2(Double(direction.dx), Double(-direction.dy)) * 180.0 / .pi
    }

    /// Unit vector the finger points along at a given rotation.
    static func fingerDirection(forRotationDegrees rotationDegrees: Double) -> CGVector {
        let radians = rotationDegrees * .pi / 180.0
        return CGVector(dx: sin(radians), dy: -cos(radians))
    }
}
