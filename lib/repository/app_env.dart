class AppEnv {
  // ─── PRODUCTION ──────────────────────────────────────────────────────────────
  // A test build can point elsewhere: --dart-define=API_BASE_URL=http://localhost:3001
  // (the web app's local checks, 8 Dec 2026). Release builds never pass it.
  static const String _api = String.fromEnvironment('API_BASE_URL', defaultValue: "https://api.aorbotreks.co.in");
  String apiBaseUrl = _api;
  String socketUrl  = _api;
  String imageUrl   = "$_api/";

  // ─── LOCAL DEVELOPMENT (uncomment to use) ───────────────────────────────────
  // Android emulator uses 10.0.2.2 to reach host machine's localhost.
  // For a physical device, replace with your machine's LAN IP (e.g. 192.168.1.X).
  // Switch back to production block above before committing/releasing.
  // ─────────────────────────────────────────────────────────────────────────────
  // String apiBaseUrl = "http://192.168.29.60:3001";
  // String socketUrl  = "http://192.168.29.60:3001";
  // String imageUrl   = "http://192.168.29.60:3001/";

  // No Razorpay key: the server sends it with each order (23 Nov 2026).
}