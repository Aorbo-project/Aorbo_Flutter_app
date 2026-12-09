import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../repository/network_url.dart';
import '../repository/repository.dart';
import '../utils/shared_preferences.dart';

/// Where this install came from (SEO plan phase 2, 19 Nov 2026: "did Google bring bookings?").
///
/// The Play install referrer carries utm_* values: the website tags its Play Store links
/// `utm_source=aorbotreks.com & utm_medium=(search engine) & utm_campaign=(page kind)`
/// (React-web src/utils/visitSource.js); shared trek / referral links add their own; a plain
/// Play Store install reports utm_source=google-play & utm_medium=organic.
///
/// Owner, 9 Dec 2026 ("tags correct ga cheye"): every account gets a tag.
/// - Play sometimes gives no usable utm_source ("(not set)", empty, or no answer): the phone's
///   installer decides instead ([fromInstaller]: Play Store, another store, or a copy installed
///   by hand).
/// - The web app has no install: [fromWebVisit] tags it `web-app` with the site that sent the
///   visitor as the medium.
///
/// Read once (ReferralLinkCapture), kept on the phone, and sent after sign-in to
/// POST /api/v1/customer/acquisition (the backend keeps the first one per customer).
/// Only short lowercase tokens are kept, so nothing personal leaves the phone.
class InstallSource {
  InstallSource._();

  static const String savedKey = 'install_source_v1';
  static const String sentKey = 'install_source_sent_v1';

  /// Set once this phone's source has been worked out (ReferralLinkCapture). v2 on 9 Dec 2026.
  static const String checkedKey = 'install_source_checked_v2';
  static final RegExp _token = RegExp(r'^[a-z0-9][a-z0-9._-]{0,39}$');

  static String? _clean(String? v) {
    final s = (v ?? '').trim().toLowerCase();
    return _token.hasMatch(s) ? s : null;
  }

  /// {source, medium, campaign} from an install referrer string, or null without a valid source.
  static Map<String, String>? parse(String? referrer) {
    if (referrer == null || referrer.isEmpty || referrer.length > 1024) return null;
    try {
      final q = Uri.splitQueryString(referrer);
      final source = _clean(q['utm_source']);
      if (source == null) return null;
      final medium = _clean(q['utm_medium']);
      final campaign = _clean(q['utm_campaign']);
      return {
        'source': source,
        if (medium != null) 'medium': medium,
        if (campaign != null) 'campaign': campaign,
      };
    } catch (_) {
      return null;
    }
  }

  /// Installer package (Android) -> tag, for when the Play referrer says nothing usable.
  static const Map<String, String> _stores = {
    'com.sec.android.app.samsungapps': 'galaxy-store',
    'com.amazon.venezia': 'amazon-appstore',
    'com.xiaomi.mipicks': 'xiaomi-store',
    'com.xiaomi.market': 'xiaomi-store',
    'com.heytap.market': 'oppo-store',
    'com.oppo.market': 'oppo-store',
    'com.bbk.appstore': 'vivo-store',
    'com.vivo.appstore': 'vivo-store',
    'com.huawei.appmarket': 'huawei-store',
  };
  static const Set<String> _byHand = {
    'com.google.android.packageinstaller',
    'com.android.packageinstaller',
    'com.android.shell',
  };

  /// Play Store install without referrer detail -> google-play / not-set; no installer, the
  /// system package installer or adb -> sideload (a copy installed by hand, e.g. a test APK).
  static Map<String, String> fromInstaller(String? installer) {
    final s = (installer ?? '').trim();
    if (s == 'com.android.vending') return {'source': 'google-play', 'medium': 'not-set'};
    if (s.isEmpty || _byHand.contains(s)) return {'source': 'sideload'};
    return {'source': _stores[s] ?? 'other-store'};
  }

  /// The Android tag: the Play referrer when it names a source, else the installer.
  static Map<String, String> forAndroid({String? referrer, String? installer}) =>
      parse(referrer) ?? fromInstaller(installer);

  /// Site that sent a web visitor (document.referrer) -> short name; null for none or ourselves.
  static String? siteOf(String? referrer) {
    final uri = Uri.tryParse((referrer ?? '').trim());
    if (uri == null || !uri.hasScheme) return null;
    var host = uri.host.toLowerCase();
    if (host.isEmpty) return null;
    if (host.startsWith('www.')) host = host.substring(4);
    bool isOrUnder(String d) => host == d || host.endsWith('.$d');
    if (isOrUnder('aorbotreks.co.in')) return null; // the web app itself / our API
    if (isOrUnder('aorbotreks.com')) return 'aorbotreks.com';
    if (RegExp(r'(^|\.)google\.[a-z.]+$').hasMatch(host)) return 'google';
    if (isOrUnder('bing.com')) return 'bing';
    if (isOrUnder('duckduckgo.com')) return 'duckduckgo';
    if (isOrUnder('yahoo.com')) return 'yahoo';
    if (isOrUnder('chatgpt.com') || isOrUnder('openai.com')) return 'chatgpt';
    if (isOrUnder('perplexity.ai')) return 'perplexity';
    if (isOrUnder('instagram.com') || isOrUnder('facebook.com') || isOrUnder('threads.net')) return 'meta';
    if (isOrUnder('youtube.com') || host == 'youtu.be') return 'youtube';
    if (isOrUnder('whatsapp.com') || host == 'wa.me') return 'whatsapp';
    if (isOrUnder('linkedin.com') || host == 'lnkd.in') return 'linkedin';
    if (host == 't.me' || isOrUnder('telegram.org')) return 'telegram';
    if (host == 't.co' || isOrUnder('x.com') || isOrUnder('twitter.com')) return 'x';
    if (isOrUnder('pinterest.com') || host == 'pin.it') return 'pinterest';
    if (isOrUnder('reddit.com')) return 'reddit';
    if (isOrUnder('quora.com')) return 'quora';
    return 'other';
  }

  /// The web app's tag: source `web-app`; medium = utm_source of the opening address (before or
  /// after '#'), else the site that sent the visitor, else `direct`; campaign = utm_campaign.
  static Map<String, String> fromWebVisit(String url, String? referrer) {
    final q = <String, String>{};
    final uri = Uri.tryParse(url);
    if (uri != null) {
      q.addAll(uri.queryParameters);
      final hashQuery = uri.fragment.indexOf('?');
      if (hashQuery >= 0) {
        try {
          q.addAll(Uri.splitQueryString(uri.fragment.substring(hashQuery + 1)));
        } catch (_) {}
      }
    }
    final campaign = _clean(q['utm_campaign']);
    return {
      'source': 'web-app',
      'medium': _clean(q['utm_source']) ?? siteOf(referrer) ?? 'direct',
      if (campaign != null) 'campaign': campaign,
    };
  }

  /// Keeps a source on this phone / browser (first one only).
  static Future<void> save(Map<String, String> source) async {
    final sp = await SpUtil.getInstance();
    if (sp.getString(savedKey) != null) return;
    await sp.putString(savedKey, json.encode(source));
  }

  /// Keeps the referrer's source on the phone (first one only); nothing when it names none.
  static Future<void> saveFromReferrer(String? referrer) async {
    final parsed = parse(referrer);
    if (parsed != null) await save(parsed);
  }

  /// Sends the saved source once per signed-in account. A network failure leaves it for next time.
  /// (The sent mark is cleared at sign-out; the saved source stays with the phone, so the next
  /// account on it is tagged too. The backend never overwrites a customer's first tag.)
  static Future<void> sendOnce({Repository? repository}) async {
    try {
      final sp = await SpUtil.getInstance();
      if (sp.getBool(sentKey) == true) return;
      final saved = sp.getString(savedKey);
      if (saved is! String || saved.isEmpty) return;
      final response = await (repository ?? Repository()).postApiCall(url: NetworkUrl.customerAcquisition, body: saved);
      if (response != null) await sp.putBool(sentKey, true);
    } catch (e) {
      // 4xx (Repository throws): the server refused this value; do not retry it forever.
      if ('$e'.contains('valid source')) {
        final sp = await SpUtil.getInstance();
        await sp.putBool(sentKey, true);
      }
      debugPrint('InstallSource: not sent: $e');
    }
  }
}
