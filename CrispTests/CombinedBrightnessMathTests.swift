import XCTest

final class CombinedBrightnessMathTests: XCTestCase {
    func testCombinedValueMapsToReferenceNits() {
        XCTAssertEqual(
            CombinedBrightnessMath.targetNits(combined: 50, referenceMaxNits: 400),
            200,
            accuracy: 0.001
        )
    }

    func testExternalUsesItsOwnAbsoluteLuminanceRange() {
        XCTAssertEqual(
            CombinedBrightnessMath.targetBrightness(
                combined: 50,
                maxBrightness: 100,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            66.667,
            accuracy: 0.001
        )
    }

    func testExternalValueConvertsBackToReferenceScale() {
        XCTAssertEqual(
            CombinedBrightnessMath.controlValue(
                brightness: 66.667,
                maxBrightness: 100,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            50,
            accuracy: 0.001
        )
    }

    func testLowExternalRangeAccountsForStackedDDCAndGammaDimming() {
        let brightness = CombinedBrightnessMath.targetBrightness(
            combined: 2,
            maxBrightness: 100,
            displayMaxNits: 400,
            referenceMaxNits: 400
        )
        XCTAssertEqual(brightness, sqrt(30), accuracy: 0.001)
        XCTAssertEqual(
            CombinedBrightnessMath.controlValue(
                brightness: brightness,
                maxBrightness: 100,
                displayMaxNits: 400,
                referenceMaxNits: 400
            ),
            2,
            accuracy: 0.001
        )
    }

    func testBuiltinUsesLinearNitsInsteadOfNativeSliderPercent() {
        XCTAssertEqual(
            CombinedBrightnessMath.builtinLinearTarget(
                combined: 50,
                referenceMaxNits: 400,
                builtinMaxNits: 600,
                adjustment: 1
            ),
            1.0 / 3.0,
            accuracy: 0.001
        )
    }

    func testBuiltinFineTuningScalesAbsoluteTarget() {
        XCTAssertEqual(
            CombinedBrightnessMath.builtinLinearTarget(
                combined: 50,
                referenceMaxNits: 400,
                builtinMaxNits: 600,
                adjustment: 0.75
            ),
            0.25,
            accuracy: 0.001
        )
    }

    func testAbsoluteAutoBrightnessInvertsCombinedMapping() {
        XCTAssertEqual(
            CombinedBrightnessMath.externalBrightnessMatchingBuiltin(
                builtinLinear: 1.0 / 3.0,
                builtinMaxNits: 600,
                externalMaxNits: 400,
                builtinAdjustment: 1
            ),
            50,
            accuracy: 0.001
        )
    }

    func testAbsoluteAutoBrightnessUsesGammaCurveOnSoftwareRoute() {
        // 200 of 400 nits: half the luminance is sqrt(0.5) of the gamma factor, not 50%.
        XCTAssertEqual(
            CombinedBrightnessMath.externalBrightnessMatchingBuiltin(
                builtinLinear: 1.0 / 3.0,
                builtinMaxNits: 600,
                externalMaxNits: 400,
                builtinAdjustment: 1,
                softwareRoute: true
            ),
            sqrt(0.5) * 100,
            accuracy: 0.001
        )
    }

    func testMissingMetadataFallsBackToProportionalSDRMapping() {
        XCTAssertEqual(
            CombinedBrightnessMath.targetBrightness(
                combined: 50,
                maxBrightness: 100,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            50,
            accuracy: 0.001
        )
        // Extra Brightness expands maxBrightness past 100%, but Combined 0...100%
        // stays in the normal SDR range instead of scaling into boost.
        XCTAssertEqual(
            CombinedBrightnessMath.targetBrightness(
                combined: 50,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            50,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CombinedBrightnessMath.targetBrightness(
                combined: 100,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            100,
            accuracy: 0.001
        )
    }

    func testExtraBrightnessPreservesLuminanceMatching() {
        XCTAssertEqual(
            CombinedBrightnessMath.targetBrightness(
                combined: 50,
                maxBrightness: 200,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            66.667,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CombinedBrightnessMath.controlValue(
                brightness: 66.667,
                maxBrightness: 200,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            50,
            accuracy: 0.001
        )
    }

    func testExtraBrightnessControlValueUsesSDRScaleAndClampsBoost() {
        XCTAssertEqual(
            CombinedBrightnessMath.controlValue(
                brightness: 100,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            100,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CombinedBrightnessMath.controlValue(
                brightness: 150,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            100,
            accuracy: 0.001
        )
    }

    func testForcedSoftwareWithoutMetadataStaysInSDRWithExtraBrightness() {
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 25,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            50,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 100,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            100,
            accuracy: 0.001
        )
    }

    func testNonFiniteCombinedTargetReturnsZero() {
        XCTAssertEqual(
            CombinedBrightnessMath.targetBrightness(
                combined: .nan,
                maxBrightness: 200,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            0,
            accuracy: 0.001
        )
    }

    func testForcedSoftwareTargetTakesSquareRootOfLuminanceFraction() {
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 25,
                maxBrightness: 100,
                displayMaxNits: 400,
                referenceMaxNits: 400
            ),
            50,
            accuracy: 0.001
        )
    }

    func testForcedSoftwareTargetScalesByNitsAndKeepsEndpoints() {
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 50,
                maxBrightness: 100,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            81.65,  // sqrt((200 / 400) / (300 / 400)) * 100 — dimmer panel runs a higher percent
            accuracy: 0.01
        )
        // The display tops out at its own max, like the DDC mapping.
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 100,
                maxBrightness: 100,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            100,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 0,
                maxBrightness: 100,
                displayMaxNits: 300,
                referenceMaxNits: 400
            ),
            0,
            accuracy: 0.001
        )
    }

    func testForcedSoftwareTargetIsMonotonic() {
        var previous = -1.0
        for step in 0...20 {
            let combined = Double(step) * 5
            let target = CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: combined,
                maxBrightness: 100,
                displayMaxNits: 400,
                referenceMaxNits: 400
            )
            XCTAssertGreaterThanOrEqual(target, previous)
            previous = target
        }
    }

    func testForcedSoftwareControlValueInvertsTargetMapping() {
        for combined in [0.0, 3, 15, 30, 50, 77, 100] {
            let percent = CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: combined,
                maxBrightness: 100,
                displayMaxNits: 400,
                referenceMaxNits: 400
            )
            XCTAssertEqual(
                CombinedBrightnessMath.forcedSoftwareControlValue(
                    brightness: percent,
                    displayMaxNits: 400,
                    referenceMaxNits: 400
                ),
                combined,
                accuracy: 0.001
            )
        }
    }

    func testForcedSoftwareControlValueSquaresTheGammaFactor() {
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareControlValue(
                brightness: 50,
                displayMaxNits: 400,
                referenceMaxNits: 400
            ),
            25,
            accuracy: 0.001
        )
    }

    func testForcedSoftwareMappingKeepsCurveWithoutNitsMetadata() {
        // The square root belongs to the gamma route, not to the metadata:
        // 1:1 scale fallback instead of the DDC-linear mapping.
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: 25,
                maxBrightness: 100,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            50,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CombinedBrightnessMath.forcedSoftwareControlValue(
                brightness: 50,
                displayMaxNits: nil,
                referenceMaxNits: nil
            ),
            25,
            accuracy: 0.001
        )
    }

    func testForcedSoftwareRoundTripWithAsymmetricNits() {
        for combined in [0.0, 3, 15, 30, 50, 77, 100] {
            let percent = CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                combined: combined,
                maxBrightness: 100,
                displayMaxNits: 300,
                referenceMaxNits: 400
            )
            XCTAssertEqual(
                CombinedBrightnessMath.forcedSoftwareControlValue(
                    brightness: percent,
                    displayMaxNits: 300,
                    referenceMaxNits: 400
                ),
                min(combined, 75),  // the dimmer panel saturates at its 300-nit ceiling
                accuracy: 0.001
            )
        }
    }

    // MARK: - Unified Combined Scale (Notch + Overdrive/Boost)

    func testScaleWithSDROverdriveOnlyHasNotchAt80PercentOfTrack() {
        let builtin = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 100, nominalMaxNits: 500, usesGammaCurve: false
        )
        let ext1 = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 301, usesGammaCurve: false
        )
        let ext2 = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: nil, usesGammaCurve: false
        )
        let scale = CombinedBrightnessMath.Scale(
            specs: [builtin, ext1, ext2], matchByLuminance: true, builtinAdjustment: 1.0
        )

        XCTAssertTrue(scale.hasNotch)
        XCTAssertTrue(scale.hasSDROverdrive)
        XCTAssertFalse(scale.hasBoost)
        XCTAssertEqual(scale.sdrEnd, 125.0, accuracy: 0.001)
        XCTAssertEqual(scale.combinedMax, 125.0, accuracy: 0.001)

        // At the notch (100): externals hit 100% and built-in matches 301/500 linear.
        XCTAssertEqual(scale.target(for: ext1, combined: 100, supportsBuiltinLinear: true), .brightness(100))
        XCTAssertEqual(scale.target(for: ext2, combined: 100, supportsBuiltinLinear: true), .brightness(100))
        if case .builtinLinear(let linear) = scale.target(for: builtin, combined: 100, supportsBuiltinLinear: true) {
            XCTAssertEqual(linear, 301.0 / 500.0, accuracy: 0.001)
        } else {
            XCTFail("Expected builtin linear target at notch")
        }

        // At combinedMax (125): externals stay at 100% and built-in reaches full SDR (1.0).
        XCTAssertEqual(scale.target(for: ext1, combined: 125, supportsBuiltinLinear: true), .brightness(100))
        XCTAssertEqual(scale.target(for: builtin, combined: 125, supportsBuiltinLinear: true), .builtinLinear(1.0))
    }

    func testScaleWithSDROverdriveAndExtraBrightnessProgressesThroughAllThreeZones() {
        let builtin = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 200, nominalMaxNits: 500, usesGammaCurve: false
        )
        let extLow = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 300, usesGammaCurve: false
        )
        let extMid = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 450, usesGammaCurve: false
        )
        let scale = CombinedBrightnessMath.Scale(
            specs: [builtin, extLow, extMid], matchByLuminance: true, builtinAdjustment: 1.0
        )

        XCTAssertEqual(scale.referenceMaxNits, 300)
        XCTAssertEqual(scale.maxSDRNits, 500)
        // extMid has (1 - 300/450)*100 = 33.3% remaining SDR travel -> 5 stops = 31.25.
        // Built-in adds 100% Extra Brightness 1:1 -> combinedMax = 231.25.
        XCTAssertEqual(scale.sdrEnd, 131.25, accuracy: 0.001)
        XCTAssertEqual(scale.combinedMax, 231.25, accuracy: 0.001)

        // Zone 1 (notch = 100): all three matched at 300 nits.
        XCTAssertEqual(scale.target(for: extLow, combined: 100, supportsBuiltinLinear: true), .brightness(100))
        if case .brightness(let midAtNotch) = scale.target(for: extMid, combined: 100, supportsBuiltinLinear: true) {
            XCTAssertEqual(midAtNotch, 300.0 / 450.0 * 100.0, accuracy: 0.01)
        } else {
            XCTFail("Expected external brightness target")
        }
        XCTAssertEqual(scale.target(for: builtin, combined: 100, supportsBuiltinLinear: true), .builtinLinear(0.6))

        // Zone 2 (75% of 300->500 = 450 nits -> 100 + 0.75 * 31.25 = 123.4375): extMid hits 100%, built-in 0.9 linear.
        let zone2At450 = 100.0 + 0.75 * (scale.sdrEnd - 100.0)
        XCTAssertEqual(scale.target(for: extLow, combined: zone2At450, supportsBuiltinLinear: true), .brightness(100))
        XCTAssertEqual(scale.target(for: extMid, combined: zone2At450, supportsBuiltinLinear: true), .brightness(100))
        if case .builtinLinear(let bLinear) = scale.target(for: builtin, combined: zone2At450, supportsBuiltinLinear: true) {
            XCTAssertEqual(bLinear, 0.9, accuracy: 0.001)
        } else {
            XCTFail("Expected builtin linear target in SDR overdrive")
        }

        // End of Zone 2 (131.25): built-in reaches 100% SDR (linear 1.0).
        XCTAssertEqual(scale.target(for: builtin, combined: 131.25, supportsBuiltinLinear: true), .builtinLinear(1.0))

        // Zone 3 (1:1 boost: +6.25 combined = +6.25% Extra Brightness; +50 = 150%, +100 = 200%).
        XCTAssertEqual(scale.target(for: extLow, combined: 181.25, supportsBuiltinLinear: true), .brightness(100))
        XCTAssertEqual(scale.target(for: extMid, combined: 181.25, supportsBuiltinLinear: true), .brightness(100))
        XCTAssertEqual(scale.target(for: builtin, combined: 137.5, supportsBuiltinLinear: true), .brightness(106.25))
        XCTAssertEqual(scale.target(for: builtin, combined: 181.25, supportsBuiltinLinear: true), .brightness(150))

        // Top (231.25): built-in hits full 200% Extra Brightness.
        XCTAssertEqual(scale.target(for: builtin, combined: 231.25, supportsBuiltinLinear: true), .brightness(200))
    }

    func testScaleControlValueRoundTripsAcrossAllThreeZones() {
        let builtin = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 200, nominalMaxNits: 500, usesGammaCurve: false
        )
        let ext = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 300, usesGammaCurve: false
        )
        let scale = CombinedBrightnessMath.Scale(
            specs: [builtin, ext], matchByLuminance: true, builtinAdjustment: 1.0
        )
        // Built-in remaining SDR = (1 - sqrt(300/500))*100 = 22.5% -> 4 stops (25.0); boost = 100.0.
        XCTAssertEqual(scale.sdrEnd, 125.0, accuracy: 0.001)
        XCTAssertEqual(scale.combinedMax, 225.0, accuracy: 0.001)

        // Zone 1: combined = 50 -> ext 50%, builtin 0.3 linear
        let z1 = scale.controlValue(for: [
            .init(spec: builtin, brightness: 55, linearBrightness: 0.3),
            .init(spec: ext, brightness: 50, linearBrightness: nil)
        ])
        XCTAssertEqual(z1, 50.0, accuracy: 0.01)

        // Exact notch: combined = 100 -> ext 100%, builtin 0.6 linear
        let notch = scale.controlValue(for: [
            .init(spec: builtin, brightness: 80, linearBrightness: 0.6),
            .init(spec: ext, brightness: 100, linearBrightness: nil)
        ])
        XCTAssertEqual(notch, 100.0, accuracy: 0.01)

        // Zone 2: combined = 112.5 -> ext 100%, builtin 0.8 linear (400 nits)
        let z2 = scale.controlValue(for: [
            .init(spec: builtin, brightness: 90, linearBrightness: 0.8),
            .init(spec: ext, brightness: 100, linearBrightness: nil)
        ])
        XCTAssertEqual(z2, 112.5, accuracy: 0.01)

        // Zone 3: combined = 175 -> ext 100%, builtin 150% (1:1 boost)
        let z3 = scale.controlValue(for: [
            .init(spec: builtin, brightness: 150, linearBrightness: 1.0),
            .init(spec: ext, brightness: 100, linearBrightness: nil)
        ])
        XCTAssertEqual(z3, 175.0, accuracy: 0.01)
    }

    func testScaleWithoutLuminanceMatchingOnlyAddsNotchForExtraBrightness() {
        let builtinNoBoost = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 100, nominalMaxNits: 500, usesGammaCurve: false
        )
        let builtinBoost = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 200, nominalMaxNits: 500, usesGammaCurve: false
        )
        let ext = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 300, usesGammaCurve: false
        )

        let plain = CombinedBrightnessMath.Scale(
            specs: [builtinNoBoost, ext], matchByLuminance: false, builtinAdjustment: 1.0
        )
        XCTAssertFalse(plain.hasNotch)
        XCTAssertEqual(plain.combinedMax, 100.0)

        let withBoost = CombinedBrightnessMath.Scale(
            specs: [builtinBoost, ext], matchByLuminance: false, builtinAdjustment: 1.0
        )
        XCTAssertTrue(withBoost.hasNotch)
        XCTAssertFalse(withBoost.hasSDROverdrive)
        XCTAssertTrue(withBoost.hasBoost)
        XCTAssertEqual(withBoost.combinedMax, 200.0)
        XCTAssertEqual(withBoost.target(for: builtinBoost, combined: 50, supportsBuiltinLinear: true), .brightness(50))
        XCTAssertEqual(withBoost.target(for: builtinBoost, combined: 100, supportsBuiltinLinear: true), .brightness(100))
        XCTAssertEqual(withBoost.target(for: builtinBoost, combined: 150, supportsBuiltinLinear: true), .brightness(150))
        XCTAssertEqual(withBoost.target(for: builtinBoost, combined: 200, supportsBuiltinLinear: true), .brightness(200))
    }

    func testKeyboardStopsLandSquarelyOnNotchSDREndAndMax() {
        var value = 0.0
        var stops: [Double] = [0.0]
        while value < 225.0 {
            value = min(225.0, BrightnessKeySteps.next(from: value, up: true))
            stops.append(value)
        }
        XCTAssertTrue(stops.contains(where: { abs($0 - 100.0) < 0.001 }))
        XCTAssertTrue(stops.contains(where: { abs($0 - 125.0) < 0.001 }))
        XCTAssertTrue(stops.contains(where: { abs($0 - 225.0) < 0.001 }))
    }

    func testHoldBrightnessUpStopsAtNotchWithOneShotBounceThenSecondPressContinues() {
        let builtin = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 200, nominalMaxNits: 500, usesGammaCurve: false
        )
        let ext = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 300, usesGammaCurve: false
        )
        let scale = CombinedBrightnessMath.Scale(
            specs: [builtin, ext], matchByLuminance: true, builtinAdjustment: 1.0
        )

        // First press + continuous hold from 50 climbs up to 100 and stops there.
        var current = 50.0
        var crossed = false
        var bounceCount = 0
        for index in 0..<20 {
            let step = scale.nextKeyTarget(
                from: current,
                up: true,
                isRepeat: index > 0,
                crossedNotchOnHold: crossed
            )
            current = step.target
            crossed = step.crossedNotch
            if step.hitNotch { bounceCount += 1 }
        }
        XCTAssertEqual(current, 100.0, accuracy: 0.001)
        XCTAssertEqual(bounceCount, 1)
        XCTAssertFalse(crossed)

        // Releasing and pressing Brightness Up a second time unlocks travel to combinedMax (225).
        let secondPress = scale.nextKeyTarget(
            from: current, up: true, isRepeat: false, crossedNotchOnHold: false
        )
        XCTAssertEqual(secondPress.target, 106.25, accuracy: 0.001)
        XCTAssertFalse(secondPress.hitNotch)
        XCTAssertTrue(secondPress.crossedNotch)

        current = secondPress.target
        crossed = secondPress.crossedNotch
        for _ in 0..<25 {
            let step = scale.nextKeyTarget(
                from: current, up: true, isRepeat: true, crossedNotchOnHold: crossed
            )
            current = step.target
            crossed = step.crossedNotch
            XCTAssertFalse(step.hitNotch)
        }
        XCTAssertEqual(current, 225.0, accuracy: 0.001)
    }

    func testFineStepUpHitsNotchAndBrightnessDownPassesNotchSmoothly() {
        let builtin = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: true, maxBrightness: 200, nominalMaxNits: 500, usesGammaCurve: false
        )
        let ext = CombinedBrightnessMath.DisplaySpec(
            isBuiltin: false, maxBrightness: 100, nominalMaxNits: 300, usesGammaCurve: false
        )
        let scale = CombinedBrightnessMath.Scale(
            specs: [builtin, ext], matchByLuminance: true, builtinAdjustment: 1.0
        )

        // One Option+Shift step below 100 still lands cleanly on the notch with a bounce.
        let land = scale.nextKeyTarget(from: 98.4375, up: true, fine: true, isRepeat: true)
        XCTAssertEqual(land.target, 100.0, accuracy: 0.001)
        XCTAssertTrue(land.hitNotch)
        XCTAssertFalse(land.crossedNotch)

        // Holding continues staying pinned at 100 with no repeat bounce.
        let held = scale.nextKeyTarget(
            from: 100.0, up: true, fine: true, isRepeat: true, crossedNotchOnHold: false
        )
        XCTAssertEqual(held.target, 100.0, accuracy: 0.001)
        XCTAssertFalse(held.hitNotch)

        // Already strictly above the notch never jumps back down on repeat.
        let above = scale.nextKeyTarget(
            from: 106.25, up: true, isRepeat: true, crossedNotchOnHold: false
        )
        XCTAssertEqual(above.target, 112.5, accuracy: 0.001)
        XCTAssertTrue(above.crossedNotch)

        // Pressing Brightness Down travels continuously from 225 to 0 without stopping.
        var down = 225.0
        for index in 0..<40 {
            let step = scale.nextKeyTarget(from: down, up: false, isRepeat: index > 0)
            XCTAssertFalse(step.hitNotch)
            down = step.target
        }
        XCTAssertEqual(down, 0.0, accuracy: 0.001)
    }
}
