import Foundation

/// Shared combined-brightness scale evaluation and display application used by
/// both `CombinedBrightnessView` and `BrightnessKeyService`.
extension BrightnessService {
    @MainActor
    func combinedSpec(for display: DisplayInfo, matchByLuminance: Bool) -> CombinedBrightnessMath.DisplaySpec {
        let usesGamma = matchByLuminance && brightnessControlRow(for: display).shown == .software
        return CombinedBrightnessMath.DisplaySpec(
            isBuiltin: display.isBuiltin,
            maxBrightness: display.maxBrightness,
            nominalMaxNits: display.nominalMaxNits,
            usesGammaCurve: usesGamma
        )
    }

    @MainActor
    func combinedScale(
        for displays: [DisplayInfo],
        matchByLuminance: Bool = SettingsService.shared.matchBrightnessByLuminance,
        builtinAdjustment: Double = SettingsService.shared.combinedBuiltinBrightnessFactor
    ) -> CombinedBrightnessMath.Scale {
        let specs = displays.map { combinedSpec(for: $0, matchByLuminance: matchByLuminance) }
        return CombinedBrightnessMath.Scale(
            specs: specs,
            matchByLuminance: matchByLuminance,
            builtinAdjustment: builtinAdjustment
        )
    }

    @MainActor
    func combinedControlValue(
        for displays: [DisplayInfo],
        scale: CombinedBrightnessMath.Scale
    ) -> Double {
        let readings = displays.map { display in
            let spec = combinedSpec(for: display, matchByLuminance: scale.matchByLuminance)
            let linear = display.isBuiltin ? linearBrightness(for: display.displayID) : nil
            return CombinedBrightnessMath.DisplayReading(
                spec: spec,
                brightness: display.brightness,
                linearBrightness: linear
            )
        }
        return scale.controlValue(for: readings)
    }

    /// Applies one display's target on `scale` smoothly, returning the target HUD level (0...100).
    @MainActor
    @discardableResult
    func applyCombinedSmooth(
        _ combined: Double,
        to display: DisplayInfo,
        scale: CombinedBrightnessMath.Scale,
        onBuiltinSettled: (@MainActor @Sendable (Double) -> Void)? = nil
    ) -> Double {
        let spec = combinedSpec(for: display, matchByLuminance: scale.matchByLuminance)
        let target = scale.target(
            for: spec,
            combined: combined,
            supportsBuiltinLinear: Self.supportsLinearBrightness
        )
        switch target {
        case .builtinLinear(let linear):
            // Stepping smoothly down from Extra Brightness to 100% SDR glides the overlay down.
            if display.brightness > 100.5, linear >= 0.999 {
                setBrightnessSmooth(100.0, for: display)
                return 100.0 / max(100.0, display.maxBrightness) * 100.0
            }
            setBuiltinLinearBrightnessSmooth(linear, for: display, onSettled: onBuiltinSettled)
            let estimatedUser = sqrt(min(1.0, max(0.0, linear))) * 100.0
            return estimatedUser / max(100.0, display.maxBrightness) * 100.0
        case .brightness(let value):
            setBrightnessSmooth(value, for: display)
            return value / max(100.0, display.maxBrightness) * 100.0
        }
    }

    /// Applies one display's target on `scale` immediately (used during live slider drags).
    @MainActor
    func applyCombinedImmediate(
        _ combined: Double,
        to display: DisplayInfo,
        scale: CombinedBrightnessMath.Scale
    ) async {
        let spec = combinedSpec(for: display, matchByLuminance: scale.matchByLuminance)
        let target = scale.target(
            for: spec,
            combined: combined,
            supportsBuiltinLinear: Self.supportsLinearBrightness
        )
        switch target {
        case .builtinLinear(let linear):
            await setBuiltinLinearBrightness(linear, for: display)
        case .brightness(let value):
            display.brightness = value
            await setBrightness(value, for: display)
        }
    }
}
