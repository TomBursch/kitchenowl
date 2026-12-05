import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/cubits/settings_cubit.dart';
import 'package:kitchenowl/enums/vibration_intensity.dart';

void main() {
  group('VibrationIntensity', () {
    test('there are exactly two levels', () {
      // Android only distinguishes two touch feedback effects for a tap, so a
      // third level would be a control that does nothing on most phones.
      expect(VibrationIntensity.values.length, 2);
    });
  });

  group('vibrationIntensityFromIndex', () {
    test('defaults to the standard click when nothing has been stored', () {
      expect(vibrationIntensityFromIndex(null), VibrationIntensity.standard);
    });

    test('round trips every enum value', () {
      for (final intensity in VibrationIntensity.values) {
        expect(vibrationIntensityFromIndex(intensity.index), intensity);
      }
    });

    test('an out-of-range stored index is clamped instead of throwing', () {
      expect(vibrationIntensityFromIndex(-1), VibrationIntensity.subtle);
      expect(vibrationIntensityFromIndex(42), VibrationIntensity.standard);
    });

    test('a strength stored by a release that had more levels still loads', () {
      expect(vibrationIntensityFromIndex(2), VibrationIntensity.standard);
    });
  });

  group('SettingsState', () {
    test('the tick is off, at standard strength, by default', () {
      const state = SettingsState();
      expect(state.shoppingListVibration, false);
      expect(state.shoppingListVibrationIntensity, VibrationIntensity.standard);
    });

    test('changing the strength does not change anything else', () {
      const state = SettingsState();
      final subtle = state.copyWith(
        shoppingListVibrationIntensity: VibrationIntensity.subtle,
      );

      expect(subtle.shoppingListVibrationIntensity, VibrationIntensity.subtle);
      expect(subtle.shoppingListVibration, state.shoppingListVibration);
      expect(subtle.shoppingListTapToRemove, state.shoppingListTapToRemove);
    });

    test('the strength is part of the state equality', () {
      const standard = SettingsState();
      const subtle = SettingsState(
        shoppingListVibrationIntensity: VibrationIntensity.subtle,
      );

      expect(standard, SettingsState());
      expect(standard, isNot(subtle));
    });
  });
}
