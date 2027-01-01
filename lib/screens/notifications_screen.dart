import 'package:arobo_app/platform/decor_loop.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:sizer/sizer.dart';

import '../controller/notification_controller.dart';
import '../utils/screen_constants.dart';
import 'package:arobo_app/theme/app_tokens.dart';
import 'package:arobo_app/theme/app_typography.dart';
import 'package:arobo_app/services/push_router.dart';
import 'package:arobo_app/giveaway/giveaway_config.dart';

// ─────────────────────────────────────────────
//  TIME HELPERS
// ─────────────────────────────────────────────
String _relativeTime(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${(diff.inDays / 7).floor()}w ago';
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
bool _isToday(DateTime? dt) => dt != null && _sameDay(dt, DateTime.now());
bool _isYesterday(DateTime? dt) =>
    dt != null &&
    _sameDay(dt, DateTime.now().subtract(const Duration(days: 1)));

// ─────────────────────────────────────────────
//  DESIGN TOKENS & META
// ─────────────────────────────────────────────
class _NT {
  static const bg = Color(0xFFF8F9FA);
  static const card = AppColors.surface;
  static const primary = Color(0xFF1A4D2E);
  static const primaryLight = Color(0xFF2C5F2D);
  static const accent = Color(0xFFF4A261);
  static const departure = Color(0xFFE76F51);
  static const reminder = Color(0xFFF4A261);
  static const booking = Color(0xFF2A9D8F);
  static const payment = Color(0xFF264653);
  static const offer = Color(0xFFE9C46A);
  static const general = Color(0xFF1A4D2E);
  static const ink = Color(0xFF1E1E1E);
  static const inkMid = AppColors.inkMid;
  static const inkLight = AppColors.inkLight;
  static const divider = AppColors.border;
}

class _NoticeMeta {
  final IconData icon;
  final Color color;
  const _NoticeMeta(this.icon, this.color);

  static _NoticeMeta of(NotificationItem n) {
    final t = '${n.title ?? ''} ${n.message ?? ''}'.toLowerCase();
    if (t.contains('departure') || t.contains('departs'))
      return const _NoticeMeta(Icons.hiking_rounded, _NT.departure);
    if (t.contains('reminder') || t.contains('starts in'))
      return const _NoticeMeta(Icons.alarm_rounded, _NT.reminder);
    if (t.contains('booking') || t.contains('confirmed'))
      return const _NoticeMeta(Icons.verified_rounded, _NT.booking);
    if (t.contains('payment') || t.contains('refund') || t.contains('paid'))
      return const _NoticeMeta(Icons.payments_rounded, _NT.payment);
    if (t.contains('offer') || t.contains('discount') || t.contains('% off'))
      return const _NoticeMeta(Icons.local_offer_rounded, _NT.offer);
    return const _NoticeMeta(Icons.terrain_rounded, _NT.general);
  }
}

// ─────────────────────────────────────────────
//  SCREEN
// ─────────────────────────────────────────────
class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen>
    with TickerProviderStateMixin {
  String _selectedFilter = 'All';

  late final AnimationController _fadeCtrl;
  late final Animation<double> _fade;
  late final AnimationController _pulseCtrl;

  final NotificationController _controller = Get.put(NotificationController());

  /// Marks it read and opens what it is about (scan E11: a tap used to only
  /// mark it read). Same mapping as a push tap.
  void _openNotification(NotificationItem item) {
    _controller.markAsRead(item);
    final target = routeForPush(item.pushData, giveawayEnabled: GiveawayConfig.enabled);
    if (target == null || Get.currentRoute == target.route) return;
    Get.toNamed(target.route, arguments: target.arguments);
  }

  final List<String> _filters = ['All', 'Unread'];

  // 🔽 FIXED: Bulletproof 7-day filter with fallbacks and debug prints
  List<NotificationItem> get _filtered {
    final now = DateTime.now();
    final recentNotifications = _controller.notifications.where((n) {
      // Fallback: If the model failed to parse the date, show it anyway!
      if (n.createdAt == null) {
        debugPrint('⚠️ Notification ${n.id} missing date, showing by default');
        return true;
      }

      final daysDifference = now.difference(n.createdAt!).inDays;

      // Debug print: Check your terminal to see exactly what the dates are calculating
      debugPrint(
        '🔍 Date Check: Now=$now | Created=${n.createdAt} | Diff=$daysDifference days',
      );

      // Keep if within 7 days OR if it's in the future (device clock behind server)
      return daysDifference <= 7 && daysDifference >= -1;
    });

    if (_selectedFilter == 'Unread') {
      return recentNotifications.where((n) => !n.isRead).toList();
    }
    return recentNotifications.toList();
  }

  // 🔽 FIXED: Unread count must match the exact same logic
  int get _unreadCount {
    final now = DateTime.now();
    return _controller.notifications.where((n) {
      if (n.isRead) return false;
      if (n.createdAt == null) return true;
      final daysDifference = now.difference(n.createdAt!).inDays;
      return daysDifference <= 7 && daysDifference >= -1;
    }).length;
  }

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
    _fade = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..decorRepeat(reverse: true);

    _controller.fetchNotifications();
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_NT.primary, _NT.primaryLight],
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(30),
          bottomRight: Radius.circular(30),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 3.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 🔧 FIX: Wrapped leading block in Expanded so the "Mark all read"
              // chip never overflows on narrow screens.
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () => Get.back(),
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                        ),
                        SizedBox(width: 2.5.w),
                        Flexible(
                          child: Text(
                            'Notifications',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.style(
                              FontSize.s20,
                              w: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Obx(
                    () => _unreadCount > 0
                        ? GestureDetector(
                            onTap: _controller.markAllAsRead,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.done_all_rounded,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Mark all read',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.style(
                                        FontSize.s9,
                                        w: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
              SizedBox(height: 1.5.h),
              Obx(
                () => Text(
                  _unreadCount > 0
                      ? 'You have $_unreadCount unread updates'
                      : 'You\'re all caught up! 🏔️',
                  style: AppType.style(
                    FontSize.s11,
                    color: Colors.white.withOpacity(0.8),
                  ),
                ),
              ),
              SizedBox(height: 2.h),
              Obx(
                () => Row(
                  children: _filters.map((f) {
                    final isSelected = _selectedFilter == f;
                    final showBadge = f == 'Unread' && _unreadCount > 0;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedFilter = f),
                      child: Container(
                        margin: const EdgeInsets.only(right: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.white
                              : Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected
                                ? Colors.white
                                : Colors.white.withOpacity(0.2),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              f,
                              style: AppType.style(
                                FontSize.s10,
                                w: FontWeight.w700,
                                color: isSelected ? _NT.primary : Colors.white,
                              ),
                            ),
                            if (showBadge) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? _NT.primary
                                      : Colors.white.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$_unreadCount',
                                  style: AppType.style(
                                    FontSize.s8,
                                    w: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionLabel(String label) {
    return Padding(
      padding: EdgeInsets.fromLTRB(2.w, 2.h, 2.w, 1.h),
      child: Text(
        label,
        style: AppType.style(
          FontSize.s11,
          w: FontWeight.w800,
          color: _NT.inkMid,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildNotificationCard(NotificationItem item, int index) {
    final meta = _NoticeMeta.of(item);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 300 + (index.clamp(0, 6)) * 60),
      curve: Curves.easeOutCubic,
      builder: (ctx, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 20 * (1 - value)),
          child: child,
        ),
      ),
      child: GestureDetector(
        onTap: () => _openNotification(item),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: _NT.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: item.isRead ? _NT.divider : meta.color.withOpacity(0.3),
              width: item.isRead ? 1 : 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 15,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Row(
              children: [
                if (!item.isRead)
                  Container(width: 4, color: meta.color)
                else
                  Container(width: 4, color: Colors.transparent),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 14, 14, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 11.w,
                          height: 11.w,
                          decoration: BoxDecoration(
                            color: meta.color.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(meta.icon, size: 20, color: meta.color),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      item.title ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.style(
                                        FontSize.s12,
                                        w: item.isRead
                                            ? FontWeight.w600
                                            : FontWeight.w800,
                                        color: _NT.ink,
                                        height: 1.3,
                                      ),
                                    ),
                                  ),
                                  if (!item.isRead)
                                    FadeTransition(
                                      opacity: _pulseCtrl,
                                      child: Container(
                                        width: 10,
                                        height: 10,
                                        margin: const EdgeInsets.only(left: 6),
                                        decoration: BoxDecoration(
                                          color: _NT.accent,
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: _NT.accent.withOpacity(
                                                0.4,
                                              ),
                                              blurRadius: 5,
                                              spreadRadius: 1,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.message ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.style(
                                  FontSize.s10,
                                  color: _NT.inkMid,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(
                                    Icons.access_time_rounded,
                                    size: 11,
                                    color: _NT.inkLight,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      _relativeTime(item.createdAt),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.style(
                                        FontSize.s9,
                                        w: FontWeight.w500,
                                        color: _NT.inkLight,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    return Obx(() {
      if (_controller.isLoading.value && _controller.notifications.isEmpty) {
        return const Center(
          child: CircularProgressIndicator(color: _NT.primary),
        );
      }

      final filtered = _filtered;
      if (filtered.isEmpty) return _buildEmptyState();

      final today = filtered.where((n) => _isToday(n.createdAt)).toList();
      final yesterday = filtered
          .where((n) => _isYesterday(n.createdAt))
          .toList();
      final earlier = filtered
          .where((n) => !_isToday(n.createdAt) && !_isYesterday(n.createdAt))
          .toList();

      final children = <Widget>[];
      var runningIndex = 0;

      void addSection(String label, List<NotificationItem> items) {
        if (items.isEmpty) return;
        children.add(_buildSectionLabel(label));
        for (var i = 0; i < items.length; i++) {
          children.add(_buildNotificationCard(items[i], runningIndex++));
        }
      }

      addSection('TODAY', today);
      addSection('YESTERDAY', yesterday);
      addSection('EARLIER', earlier);

      return RefreshIndicator(
        color: _NT.primary,
        onRefresh: _controller.fetchNotifications,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
              sliver: SliverList(delegate: SliverChildListDelegate(children)),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 25.w,
              height: 25.w,
              decoration: BoxDecoration(
                color: _NT.primary.withOpacity(0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.notifications_none_rounded,
                size: 40.sp,
                color: _NT.primary,
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              _selectedFilter == 'Unread'
                  ? 'No Unread Notifications'
                  : 'You\'re all caught up!',
              style: AppType.style(
                FontSize.s14,
                w: FontWeight.w700,
                color: _NT.ink,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              'Trek alerts and reminders will land here.',
              textAlign: TextAlign.center,
              style: AppType.style(FontSize.s10, color: _NT.inkMid),
            ),
            SizedBox(height: 3.h),
            GestureDetector(
              onTap: _controller.fetchNotifications,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: _NT.primary,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: _NT.primary.withOpacity(0.3),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Refresh',
                      style: AppType.style(
                        FontSize.s11,
                        w: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _NT.bg,
      body: FadeTransition(
        opacity: _fade,
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }
}
