import Foundation
import SwiftUI
#if os(iOS) && canImport(CoreMotion)
import CoreMotion
#endif
#if canImport(UIKit) && !os(watchOS)
import UIKit
#endif

/// Snapshot of the water surface orientation and agitation driven by device motion.
struct WaterMotionState: Equatable, Sendable {
    var gravityAngleRadians: Double = 0.0
    var sloshAngleRadians: Double = 0.0
    var sloshVelocity: Double = 0.0
    var waveEnergy: Double = 0.0
    var agitationPhase: Double = 0.0

    /// Combined surface angle in radians (gravity orientation + inertial slosh).
    var surfaceAngleRadians: Double {
        gravityAngleRadians + sloshAngleRadians
    }

    static let calm = WaterMotionState()
}

/// Supported screen orientations for mapping CoreMotion hardware axes into UI coordinates.
enum WaterInterfaceOrientation: Sendable {
    case portrait
    case portraitUpsideDown
    case landscapeLeft
    case landscapeRight

    /// Converts hardware-space `(gx, gy)` into current UI-space `(x, y)` where `+x` is right and `+y` is up.
    func adjustedVector(x: Double, y: Double) -> (x: Double, y: Double) {
        switch self {
        case .portrait:
            return (x, y)
        case .portraitUpsideDown:
            return (-x, -y)
        case .landscapeLeft:
            return (y, -x)
        case .landscapeRight:
            return (-y, x)
        }
    }
}

/// Pure deterministic physics step translating device gravity, acceleration, and rotation into water tilt and slosh.
enum WaterMotionPhysics {
    private static let maxSloshRadians = 0.24
    private static let springStiffness = 20.0
    private static let springDamping = 5.6
    private static let linearDeadzone = 0.06
    private static let rotationDeadzone = 0.25

    /// Advances `state` by `dt` seconds given device gravity, linear user acceleration, and z-axis rotation rate.
    static func step(
        state: WaterMotionState,
        dt: Double,
        gravityX: Double,
        gravityY: Double,
        gravityZ: Double,
        userAccelerationX: Double,
        userAccelerationY: Double,
        rotationRateZ: Double,
        orientation: WaterInterfaceOrientation = .portrait
    ) -> WaterMotionState {
        let clampedDt = min(0.05, max(1.0 / 120.0, dt))
        let g = orientation.adjustedVector(x: gravityX, y: gravityY)
        let accel = orientation.adjustedVector(x: userAccelerationX, y: userAccelerationY)

        // 1. Gravity orientation angle: keep water level with real-world gravity when tilted intentionally,
        //    and smoothly relax toward 0 rad when lying flat or near upright.
        let inPlaneMagnitude = hypot(g.x, g.y)
        let flatBlend = min(1.0, max(0.0, (inPlaneMagnitude - 0.14) / 0.28))
        let targetGravityAngle: Double
        if inPlaneMagnitude > 0.14 {
            // CoreMotion +Y points up while SwiftUI +Y points down; atan2(-gx, -gy) aligns bottom (+Y) with gravity.
            let rawAngle = atan2(-g.x, -g.y)
            let stabilizedAngle = abs(rawAngle) < 0.035 ? 0.0 : rawAngle
            targetGravityAngle = stabilizedAngle * flatBlend
        } else {
            targetGravityAngle = 0.0
        }

        let angleDelta = atan2(
            sin(targetGravityAngle - state.gravityAngleRadians),
            cos(targetGravityAngle - state.gravityAngleRadians)
        )
        let gravityFollowFactor = min(1.0, clampedDt * 3.8)
        let nextGravityAngle = normalizeAngle(state.gravityAngleRadians + angleDelta * gravityFollowFactor)

        // 2. Damped harmonic slosh with deadzone filtering to ignore subtle hand micro-tremors.
        let filteredAccelX = abs(accel.x) < linearDeadzone ? 0.0 : (accel.x - copysign(linearDeadzone, accel.x))
        let filteredRotationZ = abs(rotationRateZ) < rotationDeadzone ? 0.0 : (rotationRateZ - copysign(rotationDeadzone, rotationRateZ))
        let sloshImpulse = filteredAccelX * 0.52 + filteredRotationZ * 0.035
        let springAccel = -springStiffness * state.sloshAngleRadians
            - springDamping * state.sloshVelocity
            + sloshImpulse * springStiffness * 0.42
        var nextVelocity = state.sloshVelocity + springAccel * clampedDt
        var nextSlosh = state.sloshAngleRadians + nextVelocity * clampedDt
        if nextSlosh > maxSloshRadians {
            nextSlosh = maxSloshRadians
            nextVelocity *= 0.35
        } else if nextSlosh < -maxSloshRadians {
            nextSlosh = -maxSloshRadians
            nextVelocity *= 0.35
        }

        // 3. Wave agitation energy (0...1) and incremental phase integration (never multiply wall-clock time by changing speed).
        let linearMotion = hypot(accel.x, accel.y)
        let angularMotion = abs(rotationRateZ) * 0.08
        let instantAgitation = min(1.0, max(0.0, (linearMotion + angularMotion - 0.10) * 0.75))
        let decayedEnergy = state.waveEnergy * exp(-clampedDt * 2.4)
        let nextWaveEnergy = min(1.0, max(decayedEnergy, instantAgitation))
        let nextAgitationPhase = state.agitationPhase + clampedDt * nextWaveEnergy * 1.25

        return WaterMotionState(
            gravityAngleRadians: nextGravityAngle,
            sloshAngleRadians: nextSlosh,
            sloshVelocity: nextVelocity,
            waveEnergy: nextWaveEnergy,
            agitationPhase: nextAgitationPhase
        )
    }

    private static func normalizeAngle(_ angle: Double) -> Double {
        atan2(sin(angle), cos(angle))
    }
}

/// Observes `CMMotionManager` device motion on iOS to drive real-time water orientation and sloshing.
@MainActor
final class WaterMotionObserver: ObservableObject {
    @Published private(set) var state: WaterMotionState = .calm

    #if os(iOS) && canImport(CoreMotion)
    private let motionManager = CMMotionManager()
    private var lastSampleTimestamp: TimeInterval?
    private var isRunning = false
    #endif

    func start(reduceMotion: Bool) {
        #if os(iOS) && canImport(CoreMotion)
        guard !reduceMotion else {
            stop()
            return
        }
        guard !isRunning, motionManager.isDeviceMotionAvailable else { return }
        isRunning = true
        lastSampleTimestamp = nil
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated {
                self?.process(motion)
            }
        }
        #else
        if reduceMotion {
            state = .calm
        }
        #endif
    }

    func stop() {
        #if os(iOS) && canImport(CoreMotion)
        if isRunning {
            motionManager.stopDeviceMotionUpdates()
            isRunning = false
        }
        lastSampleTimestamp = nil
        #endif
        state = .calm
    }

    #if os(iOS) && canImport(CoreMotion)
    private func process(_ motion: CMDeviceMotion) {
        let dt: Double
        if let last = lastSampleTimestamp {
            dt = motion.timestamp - last
        } else {
            dt = 1.0 / 60.0
        }
        lastSampleTimestamp = motion.timestamp

        state = WaterMotionPhysics.step(
            state: state,
            dt: dt,
            gravityX: motion.gravity.x,
            gravityY: motion.gravity.y,
            gravityZ: motion.gravity.z,
            userAccelerationX: motion.userAcceleration.x,
            userAccelerationY: motion.userAcceleration.y,
            rotationRateZ: motion.rotationRate.z,
            orientation: Self.currentInterfaceOrientation()
        )
    }

    private static func currentInterfaceOrientation() -> WaterInterfaceOrientation {
        #if canImport(UIKit) && !os(watchOS)
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first

        switch scene?.effectiveGeometry.interfaceOrientation {
        case .portraitUpsideDown:
            return .portraitUpsideDown
        case .landscapeLeft:
            return .landscapeLeft
        case .landscapeRight:
            return .landscapeRight
        default:
            return .portrait
        }
        #else
        return .portrait
        #endif
    }
    #endif
}
