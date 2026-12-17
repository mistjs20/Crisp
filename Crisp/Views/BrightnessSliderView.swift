import SwiftUI

/// Sun step icon flanking a brightness slider: brightens while pressed, steps
/// once on click, and keeps stepping while held (initial delay, then repeat),
/// like holding a hardware brightness key.
struct BrightnessStepButton: View {
    let systemName: String
    let action: (_ isRepeat: Bool) -> Void

    init(systemName: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.action = { _ in action() }
    }

    init(systemName: String, repeatAwareAction: @escaping (_ isRepeat: Bool) -> Void) {
        self.systemName = systemName
        self.action = repeatAwareAction
    }

    var body: some View {
        // A Button, not a raw DragGesture: the panel's ScrollView steals a
        // DragGesture, so onEnded never fires and "pressed" sticks on.
        // ButtonStyle.isPressed always resets on release instead.
        Button(action: {}) {
            Image(systemName: systemName)
                .font(.system(size: 15))
                // Widest glyph (speaker.wave.3.fill, 24pt), so stacked
                // brightness and volume tracks line up.
                .frame(width: 24)
        }
        .buttonStyle(HoldRepeatButtonStyle(action: action))
        .accessibilityHidden(true)
    }
}

/// Lights the glyph only while physically held, and repeats the step action
/// (initial delay, then steady repeat) for as long as it stays held.
private struct HoldRepeatButtonStyle: ButtonStyle {
    let action: (_ isRepeat: Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        HoldRepeatLabel(configuration: configuration, action: action)
    }

    private struct HoldRepeatLabel: View {
        let configuration: ButtonStyleConfiguration
        let action: (_ isRepeat: Bool) -> Void
        @State private var repeatTask: Task<Void, Never>? = nil

        var body: some View {
            configuration.label
                .foregroundColor(configuration.isPressed ? .primary : .secondary)
                .contentShape(Rectangle())
                .onChange(of: configuration.isPressed) { _, pressed in
                    if pressed {
                        action(false)
                        repeatTask = Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            while !Task.isCancelled {
                                action(true)
                                try? await Task.sleep(nanoseconds: 150_000_000)
                            }
                        }
                    } else {
                        repeatTask?.cancel()
                        repeatTask = nil
                    }
                }
        }
    }
}

struct BrightnessSliderView: View {
    @ObservedObject var display: DisplayInfo
    var compact: Bool = false  // Compact mode: hides the mode label row (used for top-level inline sliders)
    /// Advanced Settings: never the mode row, not even with the debug switch.
    var inForm = false
    @State private var localBrightness: Double = 50
    @State private var isDragging: Bool = false
    @State private var ddcStatus: Bool? = nil  // nil=unknown, true=DDC, false=Software
    // Track-click vs drag: defer the first value change of an editing session. A click
    // produces a single change (glide it on release); a drag produces a stream (write live).
    @State private var dragConfirmed: Bool = false
    @State private var deferredFirstChange: Bool = false
    // While a click's fade runs, hold the thumb at the target (see the
    // display.brightness onChange below) instead of snapping back through the fade.
    @State private var clickGliding: Bool = false

    /// Debug switch: `defaults write com.crisp.app crisp.showBrightnessControlMode -bool true`
    /// (relaunch) shows the DDC/software mode row on every slider, for support threads.
    /// Read once at launch; no Settings row on purpose.
    static let showControlMode = UserDefaults.standard.bool(forKey: "crisp.showBrightnessControlMode")

    var body: some View {
        VStack(spacing: 2) {
            // Shown outside compact mode, or always when the debug switch is set.
            if !inForm, !compact || Self.showControlMode {
            HStack(spacing: 4) {
                Spacer()
                if display.hasNativeBrightness {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                    Text("System")
                        .font(.caption2)
                        .foregroundColor(.blue)
                } else if let status = ddcStatus {
                    Circle()
                        .fill(status ? Color.green : Color.orange)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                    Text(status ? "DDC" : "Software")
                        .font(.caption2)
                        .foregroundColor(status ? .green : .orange)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .accessibilityLabel(
                display.hasNativeBrightness
                    ? "Brightness control mode: System"
                    : (ddcStatus == true
                        ? "Brightness control mode: DDC hardware"
                        : "Brightness control mode: Software emulation")
            )
            }

            HStack(spacing: 8) {
                BrightnessStepButton(systemName: "sun.min.fill") { step(-brightnessStep) }

                // Native macOS slider, exactly as in the system Display panel.
                Slider(value: $localBrightness, in: 0...max(100.0, display.maxBrightness)) { editing in
                    if editing {
                        isDragging = true
                        dragConfirmed = false
                        deferredFirstChange = false
                    } else {
                        isDragging = false
                        if !dragConfirmed {
                            // A click glides to the target instead of jumping, like
                            // brightness keys and presets. Hold the thumb until it lands.
                            // Measured: see docs/ui-notes.md (BrightnessSliderView: click-glide fade)
                            clickGliding = true
                            BrightnessService.shared.setBrightnessSmooth(localBrightness, for: display, duration: 0.2)
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 600_000_000)  // fallback release
                                clickGliding = false
                                updateDDCStatus()
                            }
                        } else {
                            Task { @MainActor in
                                // Flush the final value; the coalescing writer already tracked the drag.
                                await BrightnessService.shared.setBrightness(localBrightness, for: display)
                                updateDDCStatus()
                            }
                        }
                    }
                }
                .modifier(BoostTintModifier(progress: localBrightness > 100.5 ? 1 : 0))
                .animation(.easeInOut(duration: 0.3), value: localBrightness > 100.5)
                .overlay {
                    if display.maxBrightness > 100 {
                        GeometryReader { geo in
                            // Notch at 100%: track to its right is Extra Brightness.
                            // ponytail: inset is eyeballed for .small; retune if it
                            // drifts off the thumb center at 100.
                            let inset: CGFloat = 10
                            let usable = geo.size.width - inset * 2
                            let x = inset + usable * 100.0 / display.maxBrightness
                            RoundedRectangle(cornerRadius: 0.75)
                                .fill(Color.secondary.opacity(0.55))
                                .frame(width: 1.5, height: 8)
                                .position(x: x, y: geo.size.height / 2)
                        }
                        .allowsHitTesting(false)
                    }
                }
                // Matches Control Center's own slider size per OS version.
                // Measured: see docs/ui-notes.md (BrightnessSliderView: control size by OS)
                .controlSize(SystemLook.isMacOS27OrLater ? .regular : .small)
                .accessibilityLabel("Display brightness")
                .accessibilityValue("\(Int(localBrightness))%")
                .onChange(of: localBrightness) { _, newValue in
                    guard isDragging else { return }
                    if dragConfirmed {
                        // Applies immediately; the service picks DDC or software and paces writes.
                        display.brightness = newValue
                        Task { @MainActor in
                            await BrightnessService.shared.setBrightness(newValue, for: display)
                        }
                    } else if !deferredFirstChange {
                        // Defer the first change so a click can glide instead of jumping.
                        deferredFirstChange = true
                    } else {
                        // Second change confirms a real drag: go live from here.
                        dragConfirmed = true
                        display.brightness = newValue
                        Task { @MainActor in
                            await BrightnessService.shared.setBrightness(newValue, for: display)
                        }
                    }
                }

                BrightnessStepButton(systemName: "sun.max.fill") { step(brightnessStep) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .task(id: display.displayID) {
            localBrightness = display.brightness
            updateDDCStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: BrightnessService.routeChanged)) { _ in
            updateDDCStatus()
        }
        .onChange(of: display.brightness) { _, newValue in
            // Holds at the click target until the fade catches up (see click-glide above).
            if clickGliding {
                if abs(newValue - localBrightness) < 0.75 { clickGliding = false }
                return
            }
            // External change (preset fade, keys, another app): NSSlider doesn't
            // interpolate, so track every fade step with a low threshold.
            if !isDragging && abs(newValue - localBrightness) >= 0.1 {
                localBrightness = newValue
            }
        }
    }

    private func updateDDCStatus() {
        // Software by the user's choice or in HDR: writes still ack there, so the
        // latch alone would say "DDC" while brightness goes through gamma.
        if BrightnessService.shared.brightnessControlRow(for: display).shown == .software {
            ddcStatus = .some(false)
            return
        }
        ddcStatus = BrightnessService.shared.isDDCAvailable(for: display.displayID)
    }

    /// Brightness change per tap (and per hold-repeat) of the sun buttons.
    private var brightnessStep: Double { 10.0 }

    private func step(_ delta: Double) {
        let target = max(0, min(display.maxBrightness, display.brightness + delta))
        // The smooth fade updates display.brightness per frame; localBrightness
        // follows through the existing onChange sync.
        BrightnessService.shared.setBrightnessSmooth(target, for: display)
    }
}

/// The "Combined" title over the combined brightness and volume sliders, shown when either is.
struct CombinedHeaderBlock: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionDivider()
            // Matches DisplayRowView's bold title so this reads as another row.
            // 14pt inset matches the display titles; the sliders below use 12pt.
            Text("Combined")
                .fontWeight(.semibold)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.top, 6)
                .padding(.bottom, 2)
        }
    }
}

struct CombinedBrightnessView: View {
    let displays: [DisplayInfo]
    @ObservedObject private var settings = SettingsService.shared
    @State private var combinedBrightness: Double = 50
    @State private var isDragging: Bool = false
    @State private var dragConfirmed: Bool = false
    @State private var deferredFirstChange: Bool = false
    @State private var clickGliding: Bool = false
    @State private var routeChanges = 0
    @State private var notchNudge: CGFloat = 0
    @State private var notchPulse = false
    @State private var notchBounceTask: Task<Void, Never>?
    @State private var buttonHoldCrossedNotch = false
    @State private var buttonStepTarget: Double?

    private var scale: CombinedBrightnessMath.Scale {
        BrightnessService.shared.combinedScale(
            for: displays,
            matchByLuminance: settings.matchBrightnessByLuminance,
            builtinAdjustment: settings.combinedBuiltinBrightnessFactor
        )
    }

    private var averageBrightness: Double {
        BrightnessService.shared.combinedControlValue(for: displays, scale: scale)
    }

    private func setSmooth(_ combined: Double, for display: DisplayInfo, on currentScale: CombinedBrightnessMath.Scale) {
        BrightnessService.shared.applyCombinedSmooth(combined, to: display, scale: currentScale)
    }

    private func setImmediate(_ combined: Double, for display: DisplayInfo, on currentScale: CombinedBrightnessMath.Scale) async {
        await BrightnessService.shared.applyCombinedImmediate(combined, to: display, scale: currentScale)
    }

    var body: some View {
        // Read so route, maxBrightness, or nits changes redraw the handle and notch.
        _ = routeChanges
        let currentScale = scale
        let sliderMax = max(100.0, currentScale.combinedMax)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                BrightnessStepButton(systemName: "sun.min.fill") { stepAll(-10.0) }

                Slider(value: $combinedBrightness, in: 0...sliderMax) { editing in
                    if editing {
                        isDragging = true
                        dragConfirmed = false
                        deferredFirstChange = false
                    } else {
                        isDragging = false
                        let activeScale = scale
                        if !dragConfirmed {
                            // Same click-glide as the per-display slider (see above);
                            // hold the handle until the probe-driven fades land.
                            clickGliding = true
                            for display in displays {
                                setSmooth(combinedBrightness, for: display, on: activeScale)
                            }
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 600_000_000)  // fallback release
                                clickGliding = false
                            }
                        } else {
                            // Drag ended, flush final value to all displays.
                            Task { @MainActor in
                                for display in displays {
                                    await setImmediate(combinedBrightness, for: display, on: activeScale)
                                }
                            }
                        }
                    }
                }
                .modifier(BoostTintModifier(progress: combinedBrightness > 100.5 ? 1 : 0))
                .animation(.easeInOut(duration: 0.3), value: combinedBrightness > 100.5)
                .overlay {
                    if currentScale.hasNotch {
                        GeometryReader { geo in
                            // Notch at 100: left is luminance-matched across every display;
                            // right continues brighter displays to full SDR / Extra Brightness.
                            let inset: CGFloat = 10
                            let usable = geo.size.width - inset * 2
                            let x = inset + usable * CombinedBrightnessMath.Scale.notch / sliderMax
                            let baseHeight: CGFloat = SystemLook.isMacOS27OrLater ? 10 : 8
                            RoundedRectangle(cornerRadius: 0.75)
                                .fill(notchPulse ? Color.accentColor : Color.secondary.opacity(0.55))
                                .frame(
                                    width: notchPulse ? 2.0 : 1.5,
                                    height: notchPulse ? baseHeight + 3 : baseHeight
                                )
                                .position(x: x, y: geo.size.height / 2)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .offset(x: notchNudge)
                .controlSize(SystemLook.isMacOS27OrLater ? .regular : .small)
                .accessibilityLabel("Combined brightness")
                .accessibilityValue("\(Int(combinedBrightness))%")
                .onChange(of: combinedBrightness) { _, newValue in
                    guard isDragging else { return }
                    if !dragConfirmed {
                        // Defer the first change, as in BrightnessSliderView.
                        if !deferredFirstChange { deferredFirstChange = true; return }
                        dragConfirmed = true
                    }
                    let activeScale = scale
                    Task { @MainActor in
                        for display in displays {
                            await setImmediate(newValue, for: display, on: activeScale)
                        }
                    }
                }

                BrightnessStepButton(systemName: "sun.max.fill", repeatAwareAction: { isRepeat in
                    stepAll(10.0, isRepeat: isRepeat)
                })
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 4)
        .background {
            // Mirrors the displays' real brightness so the combined handle glides in
            // sync; skipped while dragging (the drag itself drives the displays).
            ForEach(displays) { display in
                BrightnessProbe(
                    display: display,
                    onBrightnessChange: {
                        // Same click-glide hold as the per-display slider.
                        if clickGliding {
                            if abs(averageBrightness - combinedBrightness) < 0.75 { clickGliding = false }
                            return
                        }
                        if !isDragging { combinedBrightness = averageBrightness }
                    },
                    onRangeChange: {
                        routeChanges += 1
                        if !isDragging { combinedBrightness = averageBrightness }
                    }
                )
            }
        }
        .onChange(of: settings.matchBrightnessByLuminance) { _, _ in
            // The handle moves to the new scale; the displays change on the next slider move.
            if !isDragging { combinedBrightness = averageBrightness }
        }
        .onChange(of: settings.combinedBuiltinBrightnessFactor) { _, _ in
            // Visible immediately: keep the external reference fixed, re-aim the built-in.
            guard !isDragging else { return }
            let activeScale = scale
            combinedBrightness = BrightnessService.shared.combinedControlValue(for: displays, scale: activeScale)
            for display in displays where display.isBuiltin {
                setSmooth(combinedBrightness, for: display, on: activeScale)
            }
        }
        .onAppear {
            combinedBrightness = averageBrightness
        }
        .onReceive(NotificationCenter.default.publisher(for: BrightnessService.routeChanged)) { _ in
            // A fallback latch, HDR, and a click in the Brightness Control row
            // change which curve the readback uses without moving any display's
            // brightness, so the probe-driven sync keeps the old handle position.
            routeChanges += 1
            guard !isDragging else { return }
            combinedBrightness = averageBrightness
        }
        .onReceive(NotificationCenter.default.publisher(for: BrightnessKeyService.combinedNotchHit)) { _ in
            triggerNotchBounce()
        }
    }

    private func triggerNotchBounce() {
        notchBounceTask?.cancel()
        withAnimation(.spring(response: 0.12, dampingFraction: 0.55)) {
            notchNudge = 3.5
            notchPulse = true
        }
        notchBounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.45)) {
                notchNudge = 0
                notchPulse = false
            }
        }
    }

    private func stepAll(_ delta: Double, isRepeat: Bool = false) {
        let activeScale = scale
        let from = isRepeat ? (buttonStepTarget ?? combinedBrightness) : combinedBrightness
        let raw = max(0.0, min(activeScale.combinedMax, from + delta))
        let target: Double
        var hitNotch = false
        if delta > 0, activeScale.hasNotch {
            let strictlyAboveNotch = from > CombinedBrightnessMath.Scale.notch + 0.5
            let atOrAboveNotch = from >= CombinedBrightnessMath.Scale.notch - 0.75
            let canPassNotch = strictlyAboveNotch || (isRepeat ? buttonHoldCrossedNotch : atOrAboveNotch)
            if canPassNotch {
                buttonHoldCrossedNotch = true
                target = raw
            } else if atOrAboveNotch {
                buttonHoldCrossedNotch = false
                buttonStepTarget = CombinedBrightnessMath.Scale.notch
                return
            } else if raw >= CombinedBrightnessMath.Scale.notch - 0.001 {
                buttonHoldCrossedNotch = false
                target = CombinedBrightnessMath.Scale.notch
                hitNotch = true
            } else {
                buttonHoldCrossedNotch = false
                target = raw
            }
        } else {
            buttonHoldCrossedNotch = raw > CombinedBrightnessMath.Scale.notch + 0.001
            target = raw
        }
        buttonStepTarget = target
        if hitNotch { triggerNotchBounce() }
        // Handle is not moved here; it follows the displays' real brightness via
        // BrightnessProbe, so it stays in sync instead of running its own ramp.
        for display in displays {
            setSmooth(target, for: display, on: activeScale)
        }
    }
}

/// Animates the slider tint accent -> boost yellow past 100: .tint doesn't
/// interpolate on its own, so progress is the animatable data.
private struct BoostTintModifier: ViewModifier, Animatable {
    var progress: Double
    // ViewModifier's body puts the modifier on the main actor, while
    // Animatable's data is read off it, so this accessor says so itself.
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content.tint(boostTint)
    }

    private var boostTint: Color {
        guard progress > 0 else { return .accentColor }
        let fraction = min(1.0, progress)
        if #available(macOS 15.0, *) {
            return Color.accentColor.mix(with: .yellow, by: fraction)
        }
        // macOS 14: Color.mix is 15+; AppKit's blend interpolates in a
        // slightly different space, indistinguishable across a tint ramp.
        return Color(nsColor: NSColor.controlAccentColor
            .blended(withFraction: fraction, of: .systemYellow) ?? .controlAccentColor)
    }
}

/// Invisible observer of one display's brightness and scale metadata. Lets an
/// aggregate control (the combined slider) react to per-frame fades and Extra
/// Brightness toggles without owning a separate animation.
private struct BrightnessProbe: View {
    @ObservedObject var display: DisplayInfo
    let onBrightnessChange: () -> Void
    let onRangeChange: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: display.brightness) { _, _ in onBrightnessChange() }
            .onChange(of: display.maxBrightness) { _, _ in onRangeChange() }
            .onChange(of: display.nominalMaxNits) { _, _ in onRangeChange() }
    }
}
