// Whether the browser has its own share menu (navigator.share).
//
// 11 Dec 2026: without it (most laptops: Firefox, Chrome on some systems) the
// share package quietly opens an e-mail window instead. Those browsers now copy
// the link and say so. The installed apps always have a share sheet.

export 'web_share_support_stub.dart' if (dart.library.js_interop) 'web_share_support_web.dart';
