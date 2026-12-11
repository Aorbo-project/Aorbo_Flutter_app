import 'package:arobo_app/share/share_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a browser with no share menu copies the text instead of opening e-mail', () async {
    String? copied;
    var shared = false;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
      shared = true;
      return null;
    });
    await shareText('Kedarkantha on Aorbo https://x.y/t/1', isWeb: true, canShare: () => false);
    expect(copied, 'Kedarkantha on Aorbo https://x.y/t/1');
    expect(shared, isFalse);

    copied = null;
    await shareText('same', isWeb: true, canShare: () => true);
    expect(shared, isTrue);
    expect(copied, isNull);
  });
}
