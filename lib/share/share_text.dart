import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../platform/app_platform.dart';
import '../services/app_feedback.dart';
import 'web_share_support.dart';

/// Shares text with the phone's share sheet. In a browser with no share menu it
/// copies the text and says "Link copied" (instead of an e-mail window).
Future<void> shareText(String text, {String? subject, bool Function()? canShare, bool? isWeb}) async {
  final can = (canShare ?? browserCanShare)();
  if ((isWeb ?? AppPlatform.isWeb) && !can) {
    await Clipboard.setData(ClipboardData(text: text));
    AppFeedback.success('Link copied. Paste it in any chat.');
    return;
  }
  await Share.share(text, subject: subject);
}
