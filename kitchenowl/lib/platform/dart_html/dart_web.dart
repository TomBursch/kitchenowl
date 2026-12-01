import 'dart:js_interop';
import 'dart:js_interop_unsafe';

// The document's <base href>, not Uri.base: on the web Uri.base is the page
// URL, so opening a deep link (/household/1/planner) made the API base
// /household/1/planner/api and every request got index.html back.
@JS('document.baseURI')
external String get _documentBaseUri;

String getBaseUri() {
  return _documentBaseUri;
}

@JS('AudioContext')
external JSFunction get _audioContext;

/// Three short beeps. SystemSound is not available on the web.
void playAlertSound() {
  try {
    final context = _audioContext.callAsConstructor<JSObject>();
    final now = context.getProperty<JSNumber>('currentTime'.toJS).toDartDouble;
    for (int i = 0; i < 3; i++) {
      final start = now + i * 0.4;
      final oscillator = context.callMethod<JSObject>('createOscillator'.toJS);
      oscillator
          .getProperty<JSObject>('frequency'.toJS)
          .setProperty('value'.toJS, 880.toJS);
      oscillator.callMethod<JSAny?>(
        'connect'.toJS,
        context.getProperty<JSObject>('destination'.toJS),
      );
      oscillator.callMethod<JSAny?>('start'.toJS, start.toJS);
      oscillator.callMethod<JSAny?>('stop'.toJS, (start + 0.2).toJS);
    }
  } catch (_) {
    // No audio is not worth failing for
  }
}
