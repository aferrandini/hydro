import Foundation
import Testing
@testable import Hydro

@Suite("Liquid Progress Ring Motion Physics Tests")
struct WaterMotionPhysicsTests {

    @Test("Upright portrait gravity keeps water surface horizontal at 0 radians")
    func uprightPortraitGravity() {
        var state = WaterMotionState.calm
        for _ in 0..<60 {
            state = WaterMotionPhysics.step(
                state: state,
                dt: 1.0 / 60.0,
                gravityX: 0.0,
                gravityY: -1.0,
                gravityZ: 0.0,
                userAccelerationX: 0.0,
                userAccelerationY: 0.0,
                rotationRateZ: 0.0
            )
        }

        #expect(abs(state.gravityAngleRadians) < 0.001)
        #expect(abs(state.sloshAngleRadians) < 0.001)
        #expect(state.waveEnergy == 0.0)
    }

    @Test("Tilting right and left rotates water surface toward real-world gravity")
    func tiltingLeftAndRight() {
        // Right edge lower (gx = +0.5, gy = -sqrt(3)/2): water rotates counter-clockwise (-30 deg) to pool right-bottom.
        var rightState = WaterMotionState.calm
        for _ in 0..<120 {
            rightState = WaterMotionPhysics.step(
                state: rightState,
                dt: 1.0 / 60.0,
                gravityX: 0.5,
                gravityY: -0.8660254,
                gravityZ: 0.0,
                userAccelerationX: 0.0,
                userAccelerationY: 0.0,
                rotationRateZ: 0.0
            )
        }
        #expect(abs(rightState.gravityAngleRadians - (-.pi / 6.0)) < 0.02)

        // Left edge lower (gx = -0.5, gy = -sqrt(3)/2): water rotates clockwise (+30 deg) to pool left-bottom.
        var leftState = WaterMotionState.calm
        for _ in 0..<120 {
            leftState = WaterMotionPhysics.step(
                state: leftState,
                dt: 1.0 / 60.0,
                gravityX: -0.5,
                gravityY: -0.8660254,
                gravityZ: 0.0,
                userAccelerationX: 0.0,
                userAccelerationY: 0.0,
                rotationRateZ: 0.0
            )
        }
        #expect(abs(leftState.gravityAngleRadians - (.pi / 6.0)) < 0.02)
    }

    @Test("Flat device on table relaxes smoothly back to 0 without sensor jitter")
    func flatDeviceRelaxation() {
        var state = WaterMotionState(gravityAngleRadians: 0.45, sloshAngleRadians: 0.0, sloshVelocity: 0.0, waveEnergy: 0.0)
        for _ in 0..<120 {
            state = WaterMotionPhysics.step(
                state: state,
                dt: 1.0 / 60.0,
                gravityX: 0.02,
                gravityY: -0.02,
                gravityZ: -0.999,
                userAccelerationX: 0.0,
                userAccelerationY: 0.0,
                rotationRateZ: 0.0
            )
        }

        #expect(abs(state.gravityAngleRadians) < 0.01)
    }

    @Test("Device movement excites wave energy and slosh, then settles calmly")
    func movementExcitationAndDecay() {
        var state = WaterMotionState.calm

        // Simulate a sharp lateral shake impulse
        for _ in 0..<12 {
            state = WaterMotionPhysics.step(
                state: state,
                dt: 1.0 / 60.0,
                gravityX: 0.0,
                gravityY: -1.0,
                gravityZ: 0.0,
                userAccelerationX: 0.65,
                userAccelerationY: 0.25,
                rotationRateZ: 1.8
            )
        }

        #expect(state.waveEnergy > 0.5)
        #expect(abs(state.sloshAngleRadians) > 0.03)

        // Hold still and allow spring + waves to settle
        for _ in 0..<240 {
            state = WaterMotionPhysics.step(
                state: state,
                dt: 1.0 / 60.0,
                gravityX: 0.0,
                gravityY: -1.0,
                gravityZ: 0.0,
                userAccelerationX: 0.0,
                userAccelerationY: 0.0,
                rotationRateZ: 0.0
            )
        }

        #expect(state.waveEnergy < 0.02)
        #expect(abs(state.sloshAngleRadians) < 0.01)
    }

    @Test("Agitation phase integrates smoothly without backward jumps or velocity spikes while settling")
    func agitationPhaseMonotonicityDuringDecay() {
        var state = WaterMotionState(
            gravityAngleRadians: 0.0,
            sloshAngleRadians: 0.0,
            sloshVelocity: 0.0,
            waveEnergy: 0.95,
            agitationPhase: 0.0
        )

        let dt = 1.0 / 60.0
        for _ in 0..<180 {
            let previousPhase = state.agitationPhase
            state = WaterMotionPhysics.step(
                state: state,
                dt: dt,
                gravityX: 0.0,
                gravityY: 0.0,
                gravityZ: -1.0,
                userAccelerationX: 0.0,
                userAccelerationY: 0.0,
                rotationRateZ: 0.0
            )
            let delta = state.agitationPhase - previousPhase
            #expect(delta >= 0.0)
            #expect(delta <= dt * 1.25 + 0.0001)
        }

        #expect(state.waveEnergy < 0.02)
    }

    @Test("Subtle hand micro-tremors are filtered out without sloshing or wave agitation")
    func microTremorDeadzone() {
        var state = WaterMotionState.calm
        for _ in 0..<60 {
            state = WaterMotionPhysics.step(
                state: state,
                dt: 1.0 / 60.0,
                gravityX: 0.02,
                gravityY: -0.999,
                gravityZ: 0.0,
                userAccelerationX: 0.04,
                userAccelerationY: 0.03,
                rotationRateZ: 0.18
            )
        }

        #expect(state.gravityAngleRadians == 0.0)
        #expect(state.sloshAngleRadians == 0.0)
        #expect(state.waveEnergy == 0.0)
    }

    @Test("Interface orientation maps hardware gravity axes for landscape modes")
    func interfaceOrientationMapping() {
        let landscapeRight = WaterInterfaceOrientation.landscapeRight.adjustedVector(x: -1.0, y: 0.0)
        #expect(abs(landscapeRight.x - 0.0) < 0.0001)
        #expect(abs(landscapeRight.y - (-1.0)) < 0.0001)

        let landscapeLeft = WaterInterfaceOrientation.landscapeLeft.adjustedVector(x: 1.0, y: 0.0)
        #expect(abs(landscapeLeft.x - 0.0) < 0.0001)
        #expect(abs(landscapeLeft.y - (-1.0)) < 0.0001)

        let upsideDown = WaterInterfaceOrientation.portraitUpsideDown.adjustedVector(x: 0.25, y: 0.9)
        #expect(abs(upsideDown.x - (-0.25)) < 0.0001)
        #expect(abs(upsideDown.y - (-0.9)) < 0.0001)
    }
}
