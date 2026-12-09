import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: window.aorboEntry {url, referrer} from web/index.html, or null when missing.
({String url, String referrer})? webEntry() {
  try {
    final e = globalContext.getProperty<JSAny?>('aorboEntry'.toJS);
    if (e == null || !e.isA<JSObject>()) return null;
    final o = e as JSObject;
    String read(String k) {
      final v = o.getProperty<JSAny?>(k.toJS);
      return v != null && v.isA<JSString>() ? (v as JSString).toDart : '';
    }

    return (url: read('url'), referrer: read('referrer'));
  } catch (_) {
    return null;
  }
}
