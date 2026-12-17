import Foundation

/// Pure absolute-luminance mapping for the combined brightness control.
/// Display slider percentages are not comparable: Apple panels use a strongly
/// perceptual curve while DDC exposes the monitor's luminance control directly.
enum CombinedBrightnessMath {
    /// Fine tuning after the nits-based match. 1.0 means equal estimated nits.
    static let builtinAdjustmentRange: ClosedRange<Double> = 0.1...1.5
    static let defaultBuiltinAdjustment = 1.0
    /// Must stay aligned with BrightnessService's DDC + gamma blend boundary.
    static let externalGammaBlendThreshold = 15.0

    static func targetNits(combined: Double, referenceMaxNits: Double) -> Double {
        guard combined.isFinite, referenceMaxNits.isFinite, referenceMaxNits > 0 else { return 0 }
        return min(100.0, max(0.0, combined)) / 100.0 * referenceMaxNits
    }

    static func targetBrightness(
        combined: Double,
        maxBrightness: Double,
        displayMaxNits: Double?,
        referenceMaxNits: Double?
    ) -> Double {
        guard maxBrightness.isFinite, maxBrightness > 0, combined.isFinite else { return 0 }
        // Combined 0...100% stays within the normal SDR range even when Extra Brightness
        // expands display.maxBrightness past 100%, leaving the boost region to the
        // display's own slider.
        let sdrMax = min(maxBrightness, 100.0)
        guard let displayMaxNits, displayMaxNits.isFinite, displayMaxNits > 0,
              let referenceMaxNits, referenceMaxNits.isFinite, referenceMaxNits > 0 else {
            return min(sdrMax, max(0.0, combined / 100.0 * sdrMax))
        }
        let fraction = targetNits(combined: combined, referenceMaxNits: referenceMaxNits)
            / displayMaxNits
        let percent = externalBrightness(forLuminanceFraction: fraction)
        return min(sdrMax, max(0.0, percent))
    }

    static func controlValue(
        brightness: Double,
        maxBrightness: Double,
        displayMaxNits: Double?,
        referenceMaxNits: Double?
    ) -> Double {
        guard brightness.isFinite, maxBrightness.isFinite, maxBrightness > 0 else { return 0 }
        let sdrMax = min(maxBrightness, 100.0)
        let clampedBrightness = min(sdrMax, max(0.0, brightness))
        guard let displayMaxNits, displayMaxNits.isFinite, displayMaxNits > 0,
              let referenceMaxNits, referenceMaxNits.isFinite, referenceMaxNits > 0 else {
            return min(100.0, max(0.0, clampedBrightness / sdrMax * 100.0))
        }
        let fraction = externalLuminanceFraction(forBrightness: clampedBrightness)
        let nits = fraction * displayMaxNits
        return min(100.0, max(0.0, nits / referenceMaxNits * 100.0))
    }

    /// Forced-software counterpart of `targetBrightness`: the whole range goes
    /// through the gamma table, whose linear factors the panel curves into
    /// luminance ∝ factor², so the percent for a desired luminance fraction is
    /// its square root — the DDC-linear mapping leaves such a display far
    /// darker than the combined handle asks for. Without nits metadata the
    /// square root stays on a 1:1 scale (the curve belongs to the route, not
    /// to the metadata).
    static func forcedSoftwareTargetBrightness(
        combined: Double,
        maxBrightness: Double,
        displayMaxNits: Double?,
        referenceMaxNits: Double?
    ) -> Double {
        guard maxBrightness.isFinite, maxBrightness > 0 else { return 0 }
        let sdrMax = min(maxBrightness, 100.0)
        if let displayMaxNits, displayMaxNits.isFinite, displayMaxNits > 0,
           let referenceMaxNits, referenceMaxNits.isFinite, referenceMaxNits > 0 {
            let fraction = targetNits(combined: combined, referenceMaxNits: referenceMaxNits) / displayMaxNits
            let percent = sqrt(min(1.0, max(0.0, fraction))) * 100.0
            return min(sdrMax, max(0.0, percent))
        }
        // No nits metadata: keep the route's curve on the display's own SDR scale,
        // like targetBrightness's proportional fallback.
        let proportional = combined.isFinite ? combined / 100.0 : 0
        let percent = sqrt(min(1.0, max(0.0, proportional))) * sdrMax
        return min(sdrMax, max(0.0, percent))
    }

    /// Forced-software counterpart of `controlValue`: brightness percent back
    /// to the combined scale through the gamma square instead of the DDC-
    /// linear percent. Without nits metadata the square stays on a 1:1 scale.
    static func forcedSoftwareControlValue(
        brightness: Double,
        displayMaxNits: Double?,
        referenceMaxNits: Double?
    ) -> Double {
        guard brightness.isFinite else { return 0 }
        let factor = min(1.0, max(0.0, brightness / 100.0))
        guard let displayMaxNits, displayMaxNits.isFinite, displayMaxNits > 0,
              let referenceMaxNits, referenceMaxNits.isFinite, referenceMaxNits > 0 else {
            return factor * factor * 100.0
        }
        let nits = factor * factor * displayMaxNits
        return min(100.0, max(0.0, nits / referenceMaxNits * 100.0))
    }

    /// Linear native-panel level (0...1) for the same absolute target. This is
    /// passed to DisplayServicesSetLinearBrightness so macOS performs its own
    /// nonlinear user-slider conversion instead of Crisp guessing the curve.
    static func builtinLinearTarget(
        combined: Double,
        referenceMaxNits: Double,
        builtinMaxNits: Double,
        adjustment: Double
    ) -> Double {
        guard builtinMaxNits.isFinite, builtinMaxNits > 0 else { return 0 }
        let safeAdjustment = adjustment.isFinite
            ? min(builtinAdjustmentRange.upperBound, max(builtinAdjustmentRange.lowerBound, adjustment))
            : defaultBuiltinAdjustment
        let nits = targetNits(combined: combined, referenceMaxNits: referenceMaxNits) * safeAdjustment
        return min(1.0, max(0.0, nits / builtinMaxNits))
    }

    /// Absolute-mode auto brightness runs in the opposite direction: derive
    /// the external target from the built-in panel's current linear level.
    static func externalBrightnessMatchingBuiltin(
        builtinLinear: Double,
        builtinMaxNits: Double,
        externalMaxNits: Double,
        builtinAdjustment: Double,
        softwareRoute: Bool = false
    ) -> Double {
        guard builtinLinear.isFinite, builtinMaxNits.isFinite, builtinMaxNits > 0,
              externalMaxNits.isFinite, externalMaxNits > 0 else { return 0 }
        let safeAdjustment = builtinAdjustment.isFinite
            ? min(builtinAdjustmentRange.upperBound,
                  max(builtinAdjustmentRange.lowerBound, builtinAdjustment))
            : defaultBuiltinAdjustment
        let externalNits = builtinLinear * builtinMaxNits / safeAdjustment
        let fraction = externalNits / externalMaxNits
        // The whole range goes through gamma on the Software route: the forced-software curve.
        guard !softwareRoute else { return sqrt(min(1.0, max(0.0, fraction))) * 100.0 }
        return externalBrightness(forLuminanceFraction: fraction)
    }

    /// Below 15%, Crisp layers gamma dimming on top of DDC backlight dimming.
    /// The two factors multiply, so this inverse square root is required for
    /// the requested nits instead of treating the low range as linear.
    private static func externalBrightness(forLuminanceFraction fraction: Double) -> Double {
        let clamped = min(1.0, max(0.0, fraction))
        let thresholdFraction = externalGammaBlendThreshold / 100.0
        guard clamped < thresholdFraction else { return clamped * 100.0 }
        return sqrt(clamped * 100.0 * externalGammaBlendThreshold)
    }

    private static func externalLuminanceFraction(forBrightness brightness: Double) -> Double {
        let percent = min(100.0, max(0.0, brightness))
        guard percent < externalGammaBlendThreshold else { return percent / 100.0 }
        return percent / 100.0 * percent / externalGammaBlendThreshold
    }
}

// MARK: - Unified Combined Scale (Notch + Overdrive/Boost)

extension CombinedBrightnessMath {
    /// Static capability snapshot for one display participating in a combined scale.
    struct DisplaySpec: Equatable {
        let isBuiltin: Bool
        let maxBrightness: Double
        let nominalMaxNits: Double?
        let usesGammaCurve: Bool
    }

    /// Live reading for one display, used to compute the combined handle position.
    struct DisplayReading: Equatable {
        let spec: DisplaySpec
        let brightness: Double
        let linearBrightness: Double?
    }

    /// Computed brightness command for one display at a given combined position.
    enum DisplayTarget: Equatable {
        case brightness(Double)
        case builtinLinear(Double)
    }

    /// Result of stepping the combined scale via keyboard brightness keys.
    struct KeyStepResult: Equatable {
        let target: Double
        /// True on the exact press/repeat that arrives at the matched-ceiling notch (100),
        /// so the UI can play a subtle bounce cue without repeating it while held.
        let hitNotch: Bool
        /// Whether the current press/hold is cleared to travel past the notch.
        let crossedNotch: Bool
    }

    /// Shared scale for both the Combined Brightness slider and multi-display
    /// keyboard brightness keys.
    ///
    /// - `0...notch (100)`: every display stays matched up to the lowest common
    ///   SDR ceiling (`referenceMaxNits`, or 100% when luminance matching is off).
    /// - `100...sdrEnd`: displays already at their ceiling stay at 100% while
    ///   brighter SDR panels continue climbing together in nits to `maxSDRNits`.
    /// - `sdrEnd...combinedMax`: panels with Extra Brightness (`maxBrightness > 100`)
    ///   ramp smoothly from 100% into their boost region.
    ///
    /// `notch` and `sdrEnd` align on `BrightnessKeySteps.step` (6.25) so keyboard
    /// presses land squarely on the matched ceiling and full SDR, while Zone 3
    /// maps Extra Brightness 1:1 with display percent for identical step speed.
    struct Scale: Equatable {
        static let notch = 100.0

        let specs: [DisplaySpec]
        let matchByLuminance: Bool
        let safeAdjustment: Double
        let referenceMaxNits: Double?
        let maxSDRNits: Double?
        let sdrEnd: Double
        let combinedMax: Double

        var hasNotch: Bool { combinedMax > Self.notch + 0.5 }
        var hasSDROverdrive: Bool { sdrEnd > Self.notch + 0.5 }
        var hasBoost: Bool { combinedMax > sdrEnd + 0.5 }

        init(specs: [DisplaySpec], matchByLuminance: Bool, builtinAdjustment: Double) {
            self.specs = specs
            self.matchByLuminance = matchByLuminance
            let adjustment = builtinAdjustment.isFinite
                ? min(builtinAdjustmentRange.upperBound, max(builtinAdjustmentRange.lowerBound, builtinAdjustment))
                : defaultBuiltinAdjustment
            self.safeAdjustment = adjustment

            let externals = specs.filter { !$0.isBuiltin }
            let referenceSpecs = externals.isEmpty ? specs : externals
            let refNits: Double? = if matchByLuminance {
                referenceSpecs.compactMap(\.nominalMaxNits)
                    .filter { $0.isFinite && $0 > 0 }
                    .min()
            } else {
                nil
            }
            self.referenceMaxNits = refNits

            let peakNits: Double? = refNits.map { ref in
                specs.reduce(ref) { best, spec in
                    guard let ceiling = Self.effectiveSDRNits(for: spec, adjustment: adjustment) else { return best }
                    return max(best, ceiling)
                }
            }
            self.maxSDRNits = peakNits

            let overdriveSpan = Self.computeOverdriveSpan(
                specs: specs,
                referenceMaxNits: refNits,
                maxSDRNits: peakNits,
                adjustment: adjustment
            )
            // Keep Extra Brightness 1:1 with display percent (e.g. 100...200 adds 100 units)
            // so keyboard steps and slider drags keep the exact same speed past the notch.
            let boostExcess = specs.map { spec -> Double in
                guard spec.maxBrightness.isFinite, spec.maxBrightness > 100.5 else { return 0.0 }
                return spec.maxBrightness - 100.0
            }.max() ?? 0.0

            let sdrTop = Self.notch + overdriveSpan
            self.sdrEnd = sdrTop
            self.combinedMax = sdrTop + boostExcess
        }

        /// Computes the target command for `spec` at position `combined` (`0...combinedMax`).
        func target(for spec: DisplaySpec, combined: Double, supportsBuiltinLinear: Bool) -> DisplayTarget {
            let value = combined.isFinite ? min(combinedMax, max(0.0, combined)) : 0.0

            // Zone 3: Extra Brightness boost (sdrEnd...combinedMax), 1:1 with display percent.
            if hasBoost, value > sdrEnd {
                let boostOffset = value - sdrEnd
                if spec.maxBrightness > 100.5 {
                    return .brightness(min(spec.maxBrightness, max(100.0, 100.0 + boostOffset)))
                }
                return maxSDRTarget(for: spec, supportsBuiltinLinear: supportsBuiltinLinear)
            }

            // Zone 2: SDR overdrive (100...sdrEnd) — continue climbing in nits.
            if hasSDROverdrive, value > Self.notch, let ref = referenceMaxNits, let peak = maxSDRNits {
                let progress = min(1.0, max(0.0, (value - Self.notch) / (sdrEnd - Self.notch)))
                let nits = ref + progress * (peak - ref)
                return sdrTarget(for: spec, nits: nits, supportsBuiltinLinear: supportsBuiltinLinear)
            }

            // Zone 1: Luminance-matched SDR (0...100).
            if spec.isBuiltin {
                if supportsBuiltinLinear, let ref = referenceMaxNits,
                   let builtinNits = spec.nominalMaxNits, builtinNits.isFinite, builtinNits > 0 {
                    let linear = CombinedBrightnessMath.builtinLinearTarget(
                        combined: value,
                        referenceMaxNits: ref,
                        builtinMaxNits: builtinNits,
                        adjustment: safeAdjustment
                    )
                    return .builtinLinear(linear)
                }
                return .brightness(CombinedBrightnessMath.targetBrightness(
                    combined: value,
                    maxBrightness: spec.maxBrightness,
                    displayMaxNits: nil,
                    referenceMaxNits: nil
                ))
            }

            if spec.usesGammaCurve {
                return .brightness(CombinedBrightnessMath.forcedSoftwareTargetBrightness(
                    combined: value,
                    maxBrightness: spec.maxBrightness,
                    displayMaxNits: spec.nominalMaxNits,
                    referenceMaxNits: referenceMaxNits
                ))
            }
            return .brightness(CombinedBrightnessMath.targetBrightness(
                combined: value,
                maxBrightness: spec.maxBrightness,
                displayMaxNits: spec.nominalMaxNits,
                referenceMaxNits: referenceMaxNits
            ))
        }

        /// Inverts live display readings back onto `0...combinedMax`.
        func controlValue(for readings: [DisplayReading]) -> Double {
            guard !readings.isEmpty else { return 50.0 }
            let baselineAtCeiling = allBaselineAtCeiling(in: readings)

            if hasBoost, baselineAtCeiling {
                let boostOffset = readings.compactMap { reading -> Double? in
                    guard reading.spec.maxBrightness > 100.5, reading.brightness > 100.5 else { return nil }
                    return min(reading.spec.maxBrightness - 100.0, max(0.0, reading.brightness - 100.0))
                }.max()
                if let boostOffset {
                    return min(combinedMax, sdrEnd + boostOffset)
                }
            }

            if hasSDROverdrive, baselineAtCeiling, let ref = referenceMaxNits, let peak = maxSDRNits {
                let highestNits = readings.compactMap { currentOverdriveNits(for: $0, ref: ref, peak: peak) }.max()
                if let highestNits, highestNits > ref {
                    let progress = min(1.0, max(0.0, (highestNits - ref) / (peak - ref)))
                    return Self.notch + progress * (sdrEnd - Self.notch)
                }
            }

            let externals = readings.filter { !$0.spec.isBuiltin }
            let referenceReadings = externals.isEmpty ? readings : externals
            let total = referenceReadings.reduce(0.0) { sum, reading in
                sum + matchedControlValue(for: reading)
            }
            return min(Self.notch, max(0.0, total / Double(referenceReadings.count)))
        }

        /// Steps `from` along this scale for a keyboard brightness press.
        /// When `hasNotch` is true and stepping up from below the notch, a held
        /// auto-repeat stops at `notch (100)` with a one-shot `hitNotch` cue so
        /// holding Brightness Up never accidentally overshoots the matched ceiling.
        /// Releasing and pressing Brightness Up again (`isRepeat == false` at 100)
        /// unlocks travel past the notch up to `combinedMax`.
        func nextKeyTarget(
            from: Double,
            up: Bool,
            fine: Bool = false,
            isRepeat: Bool = false,
            crossedNotchOnHold: Bool = false
        ) -> KeyStepResult {
            let clampedFrom = from.isFinite ? min(combinedMax, max(0.0, from)) : 0.0
            let raw = max(0.0, min(combinedMax, BrightnessKeySteps.next(from: clampedFrom, up: up, fine: fine)))
            guard up, hasNotch else {
                return KeyStepResult(target: raw, hitNotch: false, crossedNotch: raw > Self.notch + 0.001)
            }
            let strictlyAboveNotch = clampedFrom > Self.notch + 0.5
            let atOrAboveNotch = clampedFrom >= Self.notch - 0.75
            let canPassNotch = strictlyAboveNotch || (isRepeat ? crossedNotchOnHold : atOrAboveNotch)
            if canPassNotch {
                return KeyStepResult(target: raw, hitNotch: false, crossedNotch: true)
            }
            if atOrAboveNotch {
                return KeyStepResult(target: Self.notch, hitNotch: false, crossedNotch: false)
            }
            if raw >= Self.notch - 0.001 {
                return KeyStepResult(target: Self.notch, hitNotch: true, crossedNotch: false)
            }
            return KeyStepResult(target: raw, hitNotch: false, crossedNotch: false)
        }

        // MARK: - Helpers

        /// Width of Zone 2 (SDR overdrive above `referenceMaxNits`), sized to match the
        /// pre-notch step speed (`BrightnessKeySteps.step = 6.25`) so brighter SDR panels
        /// keep the same rate per keypress and slider pixel past the notch.
        private static func computeOverdriveSpan(
            specs: [DisplaySpec],
            referenceMaxNits: Double?,
            maxSDRNits: Double?,
            adjustment: Double
        ) -> Double {
            guard let ref = referenceMaxNits, let peak = maxSDRNits, peak > ref * 1.005 else {
                return 0.0
            }
            let maxRemaining = specs.reduce(0.0) { best, spec in
                guard let ceiling = effectiveSDRNits(for: spec, adjustment: adjustment),
                      ceiling > ref * 1.005 else { return best }
                let ratio = min(1.0, max(0.0, ref / ceiling))
                // Built-in (perceptual) and gamma-routed panels spend sqrt(ratio) of their
                // slider travel reaching `ref`; DDC externals spend `ratio` linearly.
                let usedFraction = (spec.isBuiltin || spec.usesGammaCurve) ? sqrt(ratio) : ratio
                return max(best, (1.0 - usedFraction) * 100.0)
            }
            let step = BrightnessKeySteps.step
            let stops = max(1.0, (maxRemaining / step).rounded())
            return stops * step
        }

        private static func effectiveSDRNits(for spec: DisplaySpec, adjustment: Double) -> Double? {
            guard let nits = spec.nominalMaxNits, nits.isFinite, nits > 0 else { return nil }
            return spec.isBuiltin ? nits / adjustment : nits
        }

        private func maxSDRTarget(for spec: DisplaySpec, supportsBuiltinLinear: Bool) -> DisplayTarget {
            if spec.isBuiltin, supportsBuiltinLinear, referenceMaxNits != nil,
               let nits = spec.nominalMaxNits, nits.isFinite, nits > 0 {
                return .builtinLinear(1.0)
            }
            return .brightness(min(spec.maxBrightness, 100.0))
        }

        private func sdrTarget(for spec: DisplaySpec, nits: Double, supportsBuiltinLinear: Bool) -> DisplayTarget {
            if spec.isBuiltin {
                if supportsBuiltinLinear, let builtinNits = spec.nominalMaxNits, builtinNits.isFinite, builtinNits > 0 {
                    return .builtinLinear(min(1.0, max(0.0, (nits * safeAdjustment) / builtinNits)))
                }
                return .brightness(min(spec.maxBrightness, 100.0))
            }
            guard let displayNits = spec.nominalMaxNits, displayNits.isFinite, displayNits > 0 else {
                return .brightness(min(spec.maxBrightness, 100.0))
            }
            let sdrMax = min(spec.maxBrightness, 100.0)
            let fraction = min(1.0, max(0.0, nits / displayNits))
            if spec.usesGammaCurve {
                return .brightness(min(sdrMax, max(0.0, sqrt(fraction) * 100.0)))
            }
            return .brightness(min(sdrMax, max(0.0, CombinedBrightnessMath.externalBrightness(forLuminanceFraction: fraction))))
        }

        private func matchedControlValue(for reading: DisplayReading) -> Double {
            if reading.spec.usesGammaCurve {
                return CombinedBrightnessMath.forcedSoftwareControlValue(
                    brightness: reading.brightness,
                    displayMaxNits: reading.spec.nominalMaxNits,
                    referenceMaxNits: referenceMaxNits
                )
            }
            return CombinedBrightnessMath.controlValue(
                brightness: reading.brightness,
                maxBrightness: reading.spec.maxBrightness,
                displayMaxNits: reading.spec.nominalMaxNits,
                referenceMaxNits: referenceMaxNits
            )
        }

        private func allBaselineAtCeiling(in readings: [DisplayReading]) -> Bool {
            let baseline = readings.filter { reading in
                guard let ref = referenceMaxNits else { return true }
                guard let ceiling = Self.effectiveSDRNits(for: reading.spec, adjustment: safeAdjustment) else { return true }
                return ceiling <= ref * 1.005
            }
            guard !baseline.isEmpty else { return false }
            return baseline.allSatisfy { reading in
                reading.brightness >= 98.5 || (reading.spec.isBuiltin && (reading.linearBrightness ?? 0) >= 0.985)
            }
        }

        private func currentOverdriveNits(for reading: DisplayReading, ref: Double, peak: Double) -> Double? {
            guard let ceiling = Self.effectiveSDRNits(for: reading.spec, adjustment: safeAdjustment),
                  ceiling > ref * 1.005 else { return nil }
            if reading.spec.isBuiltin {
                if reading.brightness > 100.0 { return peak }
                guard let linear = reading.linearBrightness,
                      let nits = reading.spec.nominalMaxNits, nits.isFinite, nits > 0 else { return nil }
                return linear * nits / safeAdjustment
            }
            guard let nits = reading.spec.nominalMaxNits, nits.isFinite, nits > 0 else { return nil }
            let clamped = min(100.0, max(0.0, reading.brightness))
            let fraction = reading.spec.usesGammaCurve
                ? (clamped / 100.0) * (clamped / 100.0)
                : CombinedBrightnessMath.externalLuminanceFraction(forBrightness: clamped)
            return fraction * nits
        }
    }
}
