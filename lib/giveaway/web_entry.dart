// The web app's opening address and the page that sent the visitor (document.referrer),
// as web/index.html saw them before Flutter started (window.aorboEntry). The installed
// apps have neither. Used only for "where did this customer come from" (InstallSource).

export 'web_entry_stub.dart' if (dart.library.js_interop) 'web_entry_web.dart';
