import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: window.aorboPhoneWidth from web/index.html (CSS px), null when not a phone.
double? webPhoneWidth() {
  try {
    final v = globalContext.getProperty<JSAny?>('aorboPhoneWidth'.toJS);
    if (v == null || !v.isA<JSNumber>()) return null;
    final w = (v as JSNumber).toDartDouble;
    return w.isFinite && w > 0 ? w : null;
  } catch (_) {
    return null;
  }
}
