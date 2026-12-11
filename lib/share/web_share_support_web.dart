import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: true when navigator.share exists (phones, Safari, Chrome on Windows/ChromeOS).
bool browserCanShare() {
  try {
    final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
    return nav != null && nav.has('share');
  } catch (_) {
    return false;
  }
}
