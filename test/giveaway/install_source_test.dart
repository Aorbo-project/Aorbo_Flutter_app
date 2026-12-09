import 'package:arobo_app/giveaway/install_source.dart';
import 'package:arobo_app/services/session_teardown.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('InstallSource.parse (Play install referrer -> where the install came from)', () {
    test('website link: source, search engine and page kind', () {
      expect(
        InstallSource.parse('utm_source=aorbotreks.com&utm_medium=google&utm_campaign=compare'),
        {'source': 'aorbotreks.com', 'medium': 'google', 'campaign': 'compare'},
      );
    });

    test('plain Play Store install and shared links keep their own source', () {
      expect(InstallSource.parse('utm_source=google-play&utm_medium=organic'), {'source': 'google-play', 'medium': 'organic'});
      expect(InstallSource.parse('share=AbCd1234&utm_source=trek_share'), {'source': 'trek_share'});
      expect(InstallSource.parse('ref=AORBOX1Y2Z&utm_source=referral_link'), {'source': 'referral_link'});
    });

    test('nothing personal or malformed is kept', () {
      expect(InstallSource.parse(null), isNull);
      expect(InstallSource.parse(''), isNull);
      expect(InstallSource.parse('utm_medium=google'), isNull);
      expect(InstallSource.parse('utm_source=${'a' * 41}'), isNull);
      expect(InstallSource.parse('utm_source=ok&utm_medium=has%20space&utm_campaign=<x>'), {'source': 'ok'});
      expect(InstallSource.parse('utm_source=${'a' * 2000}'), isNull);
    });
  });

  group('every install gets a tag (9 Dec 2026)', () {
    test('Play referrer wins when it names a source', () {
      expect(
        InstallSource.forAndroid(referrer: 'utm_source=google-play&utm_medium=organic', installer: 'com.android.vending'),
        {'source': 'google-play', 'medium': 'organic'},
      );
    });

    test('no usable referrer: the installer decides', () {
      const play = {'source': 'google-play', 'medium': 'not-set'};
      expect(InstallSource.forAndroid(referrer: 'utm_source=(not%20set)&utm_medium=(not%20set)', installer: 'com.android.vending'), play);
      expect(InstallSource.forAndroid(referrer: null, installer: 'com.android.vending'), play);
      expect(InstallSource.forAndroid(referrer: '', installer: null), {'source': 'sideload'});
      expect(InstallSource.fromInstaller('com.google.android.packageinstaller'), {'source': 'sideload'});
      expect(InstallSource.fromInstaller('com.android.shell'), {'source': 'sideload'});
      expect(InstallSource.fromInstaller('com.sec.android.app.samsungapps'), {'source': 'galaxy-store'});
      expect(InstallSource.fromInstaller('com.some.unknown.store'), {'source': 'other-store'});
    });

    test('web app: utm in the address, else the sending site, else direct', () {
      expect(
        InstallSource.fromWebVisit('https://app.aorbotreks.co.in/?utm_source=Instagram&utm_campaign=bio#/', ''),
        {'source': 'web-app', 'medium': 'instagram', 'campaign': 'bio'},
      );
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/#/?utm_source=whatsapp', null),
          {'source': 'web-app', 'medium': 'whatsapp'});
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/', 'https://aorbotreks.com/'),
          {'source': 'web-app', 'medium': 'aorbotreks.com'});
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/', 'https://www.google.co.in/'),
          {'source': 'web-app', 'medium': 'google'});
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/', 'https://l.instagram.com/'),
          {'source': 'web-app', 'medium': 'meta'});
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/', 'https://some-blog.example/post'),
          {'source': 'web-app', 'medium': 'other'});
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/', ''), {'source': 'web-app', 'medium': 'direct'});
      // Our own pages (a reload) are not a source.
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/', 'https://app.aorbotreks.co.in/#/home'),
          {'source': 'web-app', 'medium': 'direct'});
      // Junk in the address is dropped, never stored.
      expect(InstallSource.fromWebVisit('https://app.aorbotreks.co.in/?utm_source=<x>&utm_campaign=a%20b', ''),
          {'source': 'web-app', 'medium': 'direct'});
    });

    test("a sign-out keeps the phone's tag but not the sent mark", () {
      expect(SessionTeardown.keptPrefKeys, containsAll([InstallSource.savedKey, InstallSource.checkedKey]));
      expect(SessionTeardown.keptPrefKeys, isNot(contains(InstallSource.sentKey)));
    });
  });
}
