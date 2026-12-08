import 'package:arobo_app/platform/app_platform.dart';
import 'package:flutter_test/flutter_test.dart';

// Tests run on the VM, not in a browser: this is the installed-app side of the switch.
void main() {
  test('outside a browser: not the web app, and never both phone kinds', () {
    expect(AppPlatform.isWeb, isFalse);
    expect(AppPlatform.name, isNot('web'));
    expect(AppPlatform.isAndroidApp && AppPlatform.isIOSApp, isFalse);
  });
}
