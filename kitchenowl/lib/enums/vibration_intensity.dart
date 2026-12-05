/// How strong the confirmation haptic is when a shopping list item is tapped.
///
/// Two levels, because those are the two touch feedback effects Android actually
/// distinguishes for a tap. The three impact levels [HapticFeedback] exposes
/// cannot be used for this: `mediumImpact()` is `HapticFeedbackConstants.KEYBOARD_TAP`
/// and plays the same firmware effect as `lightImpact()` (`VIRTUAL_KEY`), while
/// `heavyImpact()` (`CONTEXT_CLICK`) plays the *lighter* one.
///
/// Both levels go through `View.performHapticFeedback`, so the waveform is
/// defined by the device's vibrator hardware rather than by this app. On a phone
/// with tuned haptics it is a short pulse at the actuator's resonant frequency
/// with overdrive and braking; on a plain buzzer the framework substitutes its
/// own vibration pattern. It also respects the system "Touch feedback" setting,
/// which a raw `VibrationEffect.createOneShot` call does not.
enum VibrationIntensity {
  /// `HapticFeedbackConstants.CLOCK_TICK`: a light, high frequency tick.
  subtle,

  /// `HapticFeedbackConstants.VIRTUAL_KEY`: the click a software keyboard key
  /// press produces.
  standard,
}

/// Reads the persisted index written by [SettingsCubit]. A negative index (or a
/// hand edited preference file) clamps to `subtle`, and an index above the last
/// level - one written by a future version with more levels - clamps to
/// `standard` rather than throwing at startup.
VibrationIntensity vibrationIntensityFromIndex(int? index) =>
    index == null
        ? VibrationIntensity.standard
        : VibrationIntensity.values[
            index.clamp(0, VibrationIntensity.values.length - 1)];
