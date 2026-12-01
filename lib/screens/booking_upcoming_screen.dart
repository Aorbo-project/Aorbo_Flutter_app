import 'dart:convert';
import 'package:animated_rating_stars/animated_rating_stars.dart';
import 'package:arobo_app/controller/trek_controller.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';
import 'package:shimmer_ai/shimmer_ai.dart';
import 'package:dotted_line/dotted_line.dart';
import '../freezed_models/booking/booking_history_model.dart';
import '../models/dispute/dispute_detail_modal.dart';
import '../models/refund/refund_status_model.dart';
import '../controller/dashboard_controller.dart';
import '../utils/booking_cancel_eligibility.dart';
import '../utils/common_colors.dart';
import '../utils/custom_snackbar.dart';
import '../utils/detail_screen_ad_slot.dart';
import '../services/booking_document_service.dart';
import '../services/ticket_share_service.dart';
import '../utils/ist_date_utils.dart';
import '../utils/screen_constants.dart';
import '../widgets/rate_trek_popup.dart';
import '../offline_ticket/offline_ticket.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:arobo_app/theme/app_tokens.dart';
import 'package:arobo_app/theme/app_typography.dart';
import 'package:arobo_app/widgets/pickup_pin.dart';
import 'package:arobo_app/widgets/logger.dart';

// ─────────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────────
class _TC {
  static const bg = Color(0xFFF4F7FF);
  static const cardBg = AppColors.surface;
  static const ink = AppColors.inkStrong;
  static const inkMid = Color(0xFF64748B);
  static const inkLight = Color(0xFF94A3B8);
  static const accent = AppColors.ink;
  static const brand = Color(0xFF4271FF);
  static const brandLight = Color(0xFFEEF2FF);
  static const teal = AppColors.teal;
  static const tealLight = AppColors.tealSoft;
  static const divider = AppColors.divider;
  static const shadow = Color(0x0A000000);
  static const gold = AppColors.gold;
  static const goldDark = Color(0xFFE89B00);
  static const red = AppColors.danger;
  static const redLight = AppColors.dangerSoft;
  static const amber = AppColors.warning;
  static const amberLight = AppColors.warningSoft;
}

// ─────────────────────────────────────────────
//  TICKET CLIPPER
// ─────────────────────────────────────────────
class TicketClipper extends CustomClipper<Path> {
  final double cutoutOffset;

  TicketClipper(this.cutoutOffset);

  @override
  Path getClip(Size size) {
    double radius = 2.w;
    double circleRadius = 5.w;
    double vertPos = cutoutOffset;

    Path base = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, size.height),
          Radius.circular(radius),
        ),
      );

    Path cutouts = Path()
      ..addOval(
        Rect.fromCircle(center: Offset(0, vertPos), radius: circleRadius),
      )
      ..addOval(
        Rect.fromCircle(
          center: Offset(size.width, vertPos),
          radius: circleRadius,
        ),
      );

    return Path.combine(PathOperation.difference, base, cutouts);
  }

  @override
  bool shouldReclip(TicketClipper old) => old.cutoutOffset != cutoutOffset;
}

// ─────────────────────────────────────────────
//  SCREEN
// ─────────────────────────────────────────────
class BookingsUpcomingScreen extends StatefulWidget {
  final dynamic bookingId;

  /// When true (e.g. user tapped "Rate" on the booking card), the rating
  /// panel auto-opens once the booking loads — only for completed treks.
  /// Already-rated bookings open in read-only mode.
  final bool autoOpenRating;

  const BookingsUpcomingScreen({
    super.key,
    required this.bookingId,
    this.autoOpenRating = false,
  });

  @override
  State<BookingsUpcomingScreen> createState() => _BookingsUpcomingScreenState();
}

class _BookingsUpcomingScreenState extends State<BookingsUpcomingScreen>
    with TickerProviderStateMixin {
  final DashboardController _dashboardC = Get.find<DashboardController>();
  final TrekController _trekC = Get.find<TrekController>();

  late AnimationController _animationController;
  late AnimationController _ratingPanelController;
  late Animation<double> _ratingPanelAnim;

  bool _ratingPanelVisible = false;
  bool _isFabPressed = false;
  bool _autoOpenedRating = false;

  Set<int> openSections = {0};

  final GlobalKey _dottedKey = GlobalKey();
  final GlobalKey _cardKey = GlobalKey();

  double cutoutOffset = 0;

  bool _refundPollingStarted = false;
  Worker? _bookingDetailWorker;

  // ── Rating eligibility ───────────────────────────────────────────────────
  // A trek counts as completed when the backend says so, OR when its batch
  // end date (arrival, in IST) has passed. Cancelled bookings never qualify.
  bool _isTrekCompleted(BookingHistoryData b) {
    final status = (b.status ?? '').toLowerCase();
    if (status == 'cancelled') return false;

    if (status == 'completed' ||
        (b.trekStatus ?? '').toLowerCase() == 'completed') {
      return true;
    }

    final end = ISTDateUtils.toIST(b.batch?.endDate);
    if (end == null) return false;
    return DateTime.now().isAfter(end);
  }

  /// A trek is "ongoing" when it has already started (departure date passed)
  /// but hasn't ended yet (arrival date in the future), OR when the backend
  /// explicitly marks it as ongoing. Cancelled / completed treks never count.
  bool _isTrekOngoing(BookingHistoryData? b) {
    if (b == null) return false;

    final status = (b.status ?? '').toLowerCase();
    final trekStatus = (b.trekStatus ?? '').toLowerCase();

    if (status == 'cancelled' || status == 'completed') return false;
    if (status == 'ongoing' || trekStatus == 'ongoing') return true;

    final now = DateTime.now();
    final start = ISTDateUtils.toIST(b.batch?.startDate);
    final end = ISTDateUtils.toIST(b.batch?.endDate);

    if (start == null || end == null) return false;

    return now.isAfter(start) && now.isBefore(end);
  }

  double _ratingAsDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString()) ?? 0.0;
  }

  double _normalizeRating(double value) {
    return value.clamp(0.0, 5.0).toDouble();
  }

  /// Gets the actual rating given by the user.
  ///
  /// The booking detail API sometimes does not return rating fields, so we
  /// fall back to the booking history list, which is the same source used by
  /// CommonBookedCard.
  double _getRatingValue(BookingHistoryData? b) {
    if (b == null) return 0.0;

    final double detailRating = _ratingAsDouble(b.ratingValue);
    if (detailRating > 0) {
      return _normalizeRating(detailRating);
    }

    try {
      final listBookings = _dashboardC.bookingHistoryObserver.value.data.value
          .maybeWhen(
            success: (m) => m?.data ?? <BookingHistoryData>[],
            orElse: () => <BookingHistoryData>[],
          );

      for (final bk in listBookings) {
        if (bk.id == b.id) {
          final double listRating = _ratingAsDouble(bk.ratingValue);
          if (listRating > 0) {
            return _normalizeRating(listRating);
          }
        }
      }
    } catch (e) {
      logger.w(
        'BookingUpcomingScreen: rating value fallback lookup failed',
        error: e,
      );
    }

    return 0.0;
  }

  /// The same booking in the bookings list (null if not loaded / not there)
  /// — a fallback for fields the detail reply leaves out.
  BookingHistoryData? _listBookingFor(int? id) {
    if (id == null) return null;
    final listBookings = _dashboardC.bookingHistoryObserver.value.data.value
        .maybeWhen(
          success: (m) => m?.data ?? <BookingHistoryData>[],
          orElse: () => <BookingHistoryData>[],
        );
    for (final bk in listBookings) {
      if (bk.id == id) return bk;
    }
    return null;
  }

  /// Delegates to the single shared, type-tolerant check so this screen,
  /// the popup, and the booking card can never disagree about rated state.
  /// Also falls back to the booking history list if the detail API omits rating fields.
  bool _isRated(BookingHistoryData? b) {
    if (b == null) return false;

    final double detailRating = _ratingAsDouble(b.ratingValue);

    if (b.ratingGiven == true || detailRating > 0) {
      return true;
    }

    if (RateTrekPopup.isRated(b)) return true;

    try {
      final listBookings = _dashboardC.bookingHistoryObserver.value.data.value
          .maybeWhen(
            success: (m) => m?.data ?? <BookingHistoryData>[],
            orElse: () => <BookingHistoryData>[],
          );

      for (final bk in listBookings) {
        if (bk.id == b.id) {
          final double listRating = _ratingAsDouble(bk.ratingValue);

          if (bk.ratingGiven == true ||
              listRating > 0 ||
              RateTrekPopup.isRated(bk)) {
            return true;
          }
        }
      }
    } catch (e) {
      logger.w(
        'BookingUpcomingScreen: rating fallback lookup failed',
        error: e,
      );
    }

    return false;
  }

  /// Opens the rating screen and REFETCHES the booking detail on return,
  /// so the FAB disappears and the "You rated this trek" container appears
  /// immediately — previously the stale detail kept the FAB alive.
  Future<void> _openRateReview(
    BookingHistoryData booking,
    double rating,
  ) async {
    await Get.toNamed(
      '/rate-review',
      arguments: {'booking': booking, 'preSelectedRating': rating},
    );

    if (!mounted) return;

    if (_ratingPanelVisible) _hideRatingPanel();

    _dashboardC.getBookingDetail(bookingId: widget.bookingId ?? '0');

    // Also refresh the list so the fallback check has the latest data
    _dashboardC.loadAllBookingHistory(force: true, waitForCompletion: false);
  }

  // ──────────────────────────────────────────────────────────────────────────

  Future<void> _handleTicketDownload(BookingHistoryData? booking) async {
    if (booking == null) {
      CustomSnackBar.show(context, message: 'Booking details not available');
      return;
    }

    // One ticket at a time: a second tap while it is loading does nothing.
    if (_ticketBusy) return;
    _ticketBusy = true;

    FirebaseCrashlytics.instance.log('Popup: Ticket download dialog');

    _showTicketProgress('Generating ticket...');

    try {
      // The server's receipt (falls back to the phone-built PDF offline).
      final bytes = await BookingDocumentService.fetch(booking);

      // Close the progress dialog BEFORE the PDF viewer opens: the viewer's
      // future only ends when it is closed, so the dialog used to sit under
      // it and reappear on Back, again and again.
      _closeTicketProgress();
      if (!mounted) return;
      await BookingDocumentService.present(booking, bytes);
    } catch (e) {
      _closeTicketProgress();

      if (!mounted) return;
      CustomSnackBar.show(
        context,
        message: 'Failed to generate ticket. Please try again.',
      );
    } finally {
      _ticketBusy = false;
    }
  }

  Future<void> _handleShare(BookingHistoryData? booking) async {
    if (booking == null) {
      CustomSnackBar.show(context, message: 'Booking details not available');
      return;
    }

    if (_ticketBusy) return;
    _ticketBusy = true;

    _showTicketProgress('Preparing ticket...');

    try {
      final ticket = await TicketShareService.prepareTicket(booking);
      _closeTicketProgress();
      await TicketShareService.share(ticket, booking);
    } catch (e) {
      _closeTicketProgress();

      if (!mounted) return;
      CustomSnackBar.show(
        context,
        message: 'Unable to share at the moment. Please try again.',
      );
    } finally {
      _ticketBusy = false;
    }
  }

  bool _ticketBusy = false;
  bool _ticketProgressOpen = false;

  /// Closes only OUR progress dialog, once (never pops the screen itself).
  void _closeTicketProgress() {
    if (!_ticketProgressOpen) return;
    _ticketProgressOpen = false;
    if (Get.isDialogOpen ?? false) Get.back();
  }

  void _showTicketProgress(String label) {
    _ticketProgressOpen = true;
    Get.dialog(
      Center(
        child: Container(
          padding: EdgeInsets.all(5.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: _TC.brand),
              SizedBox(height: 2.h),
              Text(
                label,
                style: AppType.style(10.sp, color: _TC.ink),
              ),
            ],
          ),
        ),
      ),
      barrierDismissible: false,
    ).whenComplete(() => _ticketProgressOpen = false);
  }

  @override
  void initState() {
    super.initState();

    _dashboardC.getBookingDetail(bookingId: widget.bookingId ?? '0');
    _dashboardC.fetchDetailScreenAds('booking_details');

    // Ensures the rating fallback source is available even if this screen
    // is opened directly from notification / card tap.
    _dashboardC.getBookingHistory(refresh: false);

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _animationController.forward();

    _ratingPanelController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );

    _ratingPanelAnim = CurvedAnimation(
      parent: _ratingPanelController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    _bookingDetailWorker = ever(_dashboardC.bookingDetailsObserver, (result) {
      result.maybeWhen(
        success: (r) {
          final booking = (r as BookingDetailsResponseModel).data;
          if (booking == null) return;

          if (booking.status == 'cancelled' &&
              booking.id != null &&
              !_refundPollingStarted) {
            _refundPollingStarted = true;
            _trekC.startRefundPolling(booking.id!.toString());
          }

          // Auto-open the rating panel ONLY if arriving via the card's
          // "Rate" button, the trek is completed, AND it hasn't been rated yet.
          if (widget.autoOpenRating &&
              !_autoOpenedRating &&
              _isTrekCompleted(booking) &&
              !_isRated(booking)) {
            _autoOpenedRating = true;

            WidgetsBinding.instance.addPostFrameCallback((_) {
              Future.delayed(const Duration(milliseconds: 450), () {
                if (mounted && !_ratingPanelVisible) _showRatingPanel();
              });
            });
          }
        },
        orElse: () {},
      );
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateCutoutOffset();
    });
  }

  @override
  void dispose() {
    _trekC.stopRefundPolling();
    _bookingDetailWorker?.dispose();
    _animationController.dispose();
    _ratingPanelController.dispose();
    super.dispose();
  }

  void _updateCutoutOffset() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final RenderBox? box =
          _dottedKey.currentContext?.findRenderObject() as RenderBox?;
      final RenderBox? cardBox =
          _cardKey.currentContext?.findRenderObject() as RenderBox?;

      if (box != null && cardBox != null && mounted) {
        final position = box.localToGlobal(Offset.zero);
        final cardTop = cardBox.localToGlobal(Offset.zero).dy;
        final localOffset = position.dy - cardTop;

        setState(() => cutoutOffset = localOffset + box.size.height / 2);
      }
    });
  }

  void _toggleSection(int index) {
    setState(() {
      if (openSections.contains(index)) {
        openSections.remove(index);
      } else {
        openSections.add(index);
      }
    });

    Future.delayed(
      const Duration(milliseconds: 100),
      () => _updateCutoutOffset(),
    );
  }

  void _showRatingPanel() {
    setState(() => _ratingPanelVisible = true);
    _ratingPanelController.forward();
  }

  void _hideRatingPanel() {
    _ratingPanelController.reverse().then((_) {
      if (mounted) setState(() => _ratingPanelVisible = false);
    });
  }

  List<Color> _getStatusGradient(String? status) {
    switch (status) {
      case 'confirmed':
        return [AppColors.teal, const Color(0xFF0D9488)];
      case 'completed':
        return [const Color(0xFF4271FF), const Color(0xFF6366F1)];
      case 'cancelled':
        return [AppColors.danger, const Color(0xFFEF4444)];
      default:
        return [const Color(0xFFEA580C), const Color(0xFFF97316)];
    }
  }

  String _getStatusText(String? status) {
    switch (status) {
      case 'confirmed':
        return 'Confirmed';
      case 'completed':
        return 'Completed';
      case 'cancelled':
        return 'Cancelled';
      default:
        return status?.toUpperCase() ?? 'PENDING';
    }
  }

  String _getPaymentStatusText(String? status) {
    switch (status) {
      case 'full_paid':
        return 'Fully Paid';
      case 'partial':
        return 'Partially Paid';
      case 'pending':
        return 'Pending';
      default:
        return status ?? 'N/A';
    }
  }

  Widget _sectionHeader(String title, int index) {
    final bool isOpen = openSections.contains(index);

    return InkWell(
      onTap: () => _toggleSection(index),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.6.h),
        child: Row(
          children: [
            Container(
              width: 7.w,
              height: 7.w,
              decoration: BoxDecoration(
                color: _TC.accent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _sectionIcon(index),
                color: Colors.white,
                size: 3.8.w,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                title,
                style: AppType.style(12.sp, w: FontWeight.w700, color: _TC.ink),
              ),
            ),
            AnimatedRotation(
              turns: isOpen ? 0.5 : 0,
              duration: const Duration(milliseconds: 250),
              child: Container(
                width: 7.w,
                height: 7.w,
                decoration: BoxDecoration(
                  color: isOpen ? _TC.accent : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 4.5.w,
                  color: isOpen ? Colors.white : _TC.inkMid,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _sectionIcon(int index) {
    switch (index) {
      case 0:
        return Icons.confirmation_number_outlined;
      case 1:
        return Icons.terrain_rounded;
      case 2:
        return Icons.account_balance_wallet_outlined;
      default:
        return Icons.info_outline;
    }
  }

  /// "Boarding Point" with the pickup's kind + meeting spot as one grey line and a small pin
  /// that opens Google Maps directions (owner, 17 Nov 2026). Older pickups: name only, no pin.
  Widget _boardingPointRow(Trek? trek) {
    final name = (trek?.boardingPoint ?? '').trim();
    final kind = (trek?.boardingKind ?? '').trim();
    final note = (trek?.boardingNote ?? '').trim();
    final pin = hasPickupPin(trek?.boardingLat, trek?.boardingLon);
    if (kind.isEmpty && note.isEmpty && !pin) {
      return _ticketRow('Boarding Point', name.isEmpty ? 'To be announced' : name);
    }
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.9.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text('Boarding Point', style: AppType.style(9.sp, color: _TC.inkMid)),
          ),
          Expanded(
            flex: 6,
            child: TicketPickupValue(
              name: name.isEmpty ? 'To be announced' : name,
              kind: kind,
              note: note,
              lat: trek?.boardingLat,
              lon: trek?.boardingLon,
              fontSize: 9.sp,
              inkColor: _TC.ink,
              mutedColor: _TC.inkMid,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticketRow(String title, String value, {bool isHighlight = false}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.9.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(title, style: AppType.style(9.sp, color: _TC.inkMid)),
          ),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppType.style(
                9.sp,
                w: isHighlight ? FontWeight.w700 : FontWeight.w500,
                color: isHighlight ? _TC.brand : _TC.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic>? _parseFinanceSnapshot(String? jsonStr) {
    if (jsonStr == null || jsonStr.isEmpty) return null;
    try {
      return jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  String _fmtCurrency(dynamic value) {
    if (value == null) return '₹0';

    if (value is num) {
      final hasDecimal = value != value.roundToDouble();
      return '₹${hasDecimal ? value.toStringAsFixed(2) : value.toInt().toString()}';
    }

    return '₹$value';
  }

  String _capitalize(String? value) {
    if (value == null || value.isEmpty) return 'N/A';
    return value[0].toUpperCase() + value.substring(1);
  }

  // Customer-facing payment-method label. "razorpay" is the gateway, not a
  // payment method — the customer should never see that word. Real instruments
  // get a clean name; the gateway name (or anything unknown) shows as "Online".
  String _prettyPaymentMethod(String? value) {
    switch ((value ?? '').trim().toLowerCase()) {
      case 'upi':
        return 'UPI';
      case 'card':
        return 'Card';
      case 'netbanking':
        return 'Netbanking';
      case 'wallet':
        return 'Wallet';
      case 'emi':
        return 'EMI';
      case '':
      case 'n/a':
      case 'razorpay':
      case 'online':
        return 'Online';
      default:
        return _capitalize(value);
    }
  }

  Widget _financeGroupHeader(String title) {
    return Padding(
      padding: EdgeInsets.only(top: 1.2.h, bottom: 0.3.h),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: _TC.accent.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          title,
          style: AppType.style(
            8.sp,
            w: FontWeight.w700,
            color: _TC.accent,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }

  Widget _buildTicketCard(BookingHistoryData? booking) {
    if (booking == null) return const SizedBox.shrink();

    final trek = booking.trek;
    final batch = booking.batch;

    final startDate = ISTDateUtils.toIST(batch?.startDate);
    final endDate = ISTDateUtils.toIST(batch?.endDate);
    final bookingDate = ISTDateUtils.toIST(booking.bookingDate);

    final String sourceCity = booking.sourceCityName ?? 'Not available';
    final String destinationName =
        trek?.destinationName ?? trek?.title ?? 'N/A';

    final cardContent = Container(
      key: _cardKey,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // HEADER
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 2.5.h),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _getStatusGradient(booking.status),
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    trek?.title ?? 'Trek Details',
                    style: AppType.style(
                      18.sp,
                      w: FontWeight.w800,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                ),
                SizedBox(width: 2.w),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 1.5.w),
                      Text(
                        _getStatusText(booking.status).toUpperCase(),
                        style: AppType.style(
                          8.sp,
                          w: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // DATE ROW
          Padding(
            padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 0),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DEPARTURE',
                        style: AppType.style(
                          7.sp,
                          w: FontWeight.w600,
                          color: _TC.inkLight,
                          letterSpacing: 0.8,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        startDate != null
                            ? DateFormat('E, dd MMM').format(startDate)
                            : '-',
                        style: AppType.style(
                          13.sp,
                          w: FontWeight.w700,
                          color: _TC.ink,
                        ),
                      ),
                      SizedBox(height: 0.2.h),
                      Text(
                        sourceCity,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.style(8.sp, color: _TC.inkMid),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Column(
                    children: [
                      Icon(Icons.hiking_rounded, size: 5.w, color: _TC.ink),
                      SizedBox(height: 0.5.h),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 2.w,
                          vertical: 0.4.h,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          trek?.duration
                                  ?.replaceAll('Days', 'D')
                                  .replaceAll('Nights', 'N') ??
                              '-',
                          style: AppType.style(
                            8.sp,
                            w: FontWeight.w600,
                            color: _TC.inkMid,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'ARRIVAL',
                        style: AppType.style(
                          7.sp,
                          w: FontWeight.w600,
                          color: _TC.inkLight,
                          letterSpacing: 0.8,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        endDate != null
                            ? DateFormat('E, dd MMM').format(endDate)
                            : '-',
                        textAlign: TextAlign.right,
                        style: AppType.style(
                          13.sp,
                          w: FontWeight.w700,
                          color: _TC.ink,
                        ),
                      ),
                      SizedBox(height: 0.2.h),
                      Text(
                        sourceCity,
                        textAlign: TextAlign.right,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.style(8.sp, color: _TC.inkMid),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          SizedBox(height: 3.h),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: 1.w),
            child: DottedLine(
              key: _dottedKey,
              dashColor: _TC.divider,
              dashLength: 3.5.w,
              dashGapLength: 4.w,
              lineThickness: 1.5,
            ),
          ),

          SizedBox(height: 2.h),

          // SECTIONS
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: Column(
              children: [
                // Booking Details
                _sectionHeader('Booking Details', 0),
                if (openSections.contains(0)) ...[
                  Container(
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: isOfflineTicket(booking)
                          ? _offlineBookingRows(booking, bookingDate)
                          : [
                        _ticketRow(
                          'TBR ID',
                          batch?.tbrId ?? 'N/A',
                          isHighlight: true,
                        ),
                        _dividerLine(),
                        _ticketRow(
                          'Booking ID',
                          booking.bookingNumber ?? 'N/A',
                        ),
                        _dividerLine(),
                        _ticketRow(
                          'Booking Date',
                          bookingDate != null
                              ? DateFormat('E, d MMM yyyy').format(bookingDate)
                              : 'N/A',
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 1.5.h),
                  if (booking.travelers?.isNotEmpty == true) ...[
                    Padding(
                      padding: EdgeInsets.only(bottom: 1.h),
                      child: Row(
                        children: [
                          Icon(
                            Icons.people_outline_rounded,
                            size: 4.w,
                            color: _TC.inkMid,
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            'Traveller Details',
                            style: AppType.style(
                              10.sp,
                              w: FontWeight.w700,
                              color: _TC.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _TC.divider),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.w,
                              vertical: 1.h,
                            ),
                            decoration: BoxDecoration(
                              color: _TC.accent.withValues(alpha: 0.04),
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(12),
                                topRight: Radius.circular(12),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Text(
                                    'Name',
                                    style: _tableHeaderStyle(),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Age',
                                    style: _tableHeaderStyle(),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    'Gender',
                                    style: _tableHeaderStyle(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ...?booking.travelers?.asMap().entries.map((e) {
                            final t = e.value;
                            final isLast =
                                e.key == (booking.travelers!.length - 1);

                            return Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 3.w,
                                vertical: 1.h,
                              ),
                              decoration: BoxDecoration(
                                border: isLast
                                    ? null
                                    : const Border(
                                        bottom: BorderSide(
                                          color: AppColors.divider,
                                        ),
                                      ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Text(
                                      t.traveler?.name ?? '-',
                                      style: AppType.style(
                                        9.sp,
                                        w: FontWeight.w600,
                                        color: _TC.ink,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      t.traveler?.age?.toString() ?? '-',
                                      style: AppType.style(
                                        9.sp,
                                        color: _TC.inkMid,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      t.traveler?.gender ?? '-',
                                      style: AppType.style(
                                        9.sp,
                                        color: _TC.inkMid,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    SizedBox(height: 1.5.h),
                  ],
                ],

                Container(height: 1, color: _TC.divider),

                // Trek Details
                _sectionHeader('Trek Details', 1),
                if (openSections.contains(1)) ...[
                  Container(
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        _ticketRow(
                          'Trek Operator',
                          trek?.vendor?.businessName ?? 'N/A',
                        ),
                        _dividerLine(),
                        _ticketRow('Source City', sourceCity),
                        _dividerLine(),
                        _boardingPointRow(trek),
                        _dividerLine(),
                        _ticketRow(
                          'Boarding Time',
                          trek?.boardingTime ?? 'N/A',
                        ),
                        _dividerLine(),
                        _ticketRow('Destination', destinationName),
                        _dividerLine(),
                        _ticketRow(
                          'Trek Captain',
                          trek?.captainName ?? 'To be announced',
                        ),
                        _dividerLine(),
                        _ticketRow(
                          'Captain Contact',
                          trek?.captainPhone ?? 'Not available',
                        ),
                        // The organiser's own choice only (19 Nov 2026): no made-up "Moderate".
                        if ((trek?.difficulty ?? '').trim().isNotEmpty) ...[
                          _dividerLine(),
                          _ticketRow(
                            'Difficulty',
                            '${trek!.difficulty![0].toUpperCase()}${trek.difficulty!.substring(1)}',
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: 1.5.h),
                ],

                Container(height: 1, color: _TC.divider),

                // Payment Details
                _sectionHeader('Payment Details', 2),
                if (openSections.contains(2)) ...[
                  Container(
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Builder(
                      builder: (context) {
                        // Paid to the organiser directly: what they recorded, nothing more.
                        if (isOfflineTicket(booking)) return _offlinePaymentRows(booking);
                        final snap = _parseFinanceSnapshot(
                          booking.financeSnapshot,
                        );

                        final travelerCount =
                            snap?['traveler_count'] ??
                            booking.totalTravelers ??
                            1;

                        final origBaseFare =
                            snap?['original_base_fare'] ??
                            booking.totalBasicCost ??
                            '0';

                        final farePerPerson =
                            snap?['original_base_fare_per_person'];

                        final vendorDiscount =
                            snap?['vendor_discount'] ??
                            booking.vendorDiscount ??
                            '0';

                        final couponId = snap?['coupon_id'];

                        final couponDiscount =
                            snap?['coupon_discount'] ??
                            booking.couponDiscount ??
                            '0';

                        final finalBaseFare = snap?['final_base_fare'];

                        final gst5 =
                            snap?['gst_5_percent'] ?? booking.gstAmount ?? '0';

                        final platformFee =
                            snap?['platform_fee'] ??
                            booking.platformFees ??
                            '0';

                        final insuranceFee =
                            snap?['insurance_fee'] ??
                            booking.insuranceAmount ??
                            '0';

                        final cancelProtectFee =
                            snap?['cancellation_protection_fee'] ??
                            booking.freeCancellationAmount ??
                            '0';

                        final finalAmount =
                            snap?['final_amount'] ?? booking.finalAmount ?? '0';

                        final cancelPolicy =
                            snap?['cancellation_policy_type'] ??
                            booking.cancellationPolicyType ??
                            'standard';

                        final advanceAmt =
                            snap?['advance_amount'] ??
                            booking.advanceAmount ??
                            '0';

                        final remainingAmt =
                            snap?['remaining_amount'] ??
                            booking.remainingAmount ??
                            '0';

                        final amountPaidNow = snap?['amount_paid_now'];

                        final paymentMethod =
                            snap?['payment_method'] ??
                            booking.paymentMethod ??
                            'N/A';

                        final bool isFlexible =
                            cancelPolicy?.toString().toLowerCase() ==
                            'flexible';

                        final bool isFullPaid =
                            booking.paymentStatus == 'full_paid';

                        final bool showAdvanceAndRemaining =
                            !(isFlexible && isFullPaid) && !(!isFlexible);

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _financeGroupHeader('Base Fare Calculation'),
                            _ticketRow('Traveler Count', '$travelerCount'),
                            _dividerLine(),
                            _ticketRow(
                              'Original Base Fare',
                              _fmtCurrency(origBaseFare),
                            ),
                            if (farePerPerson != null) ...[
                              _dividerLine(),
                              _ticketRow(
                                'Base Fare / Person',
                                _fmtCurrency(farePerPerson),
                              ),
                            ],
                            _dividerLine(),
                            _ticketRow(
                              'Vendor Discount',
                              '-${_fmtCurrency(vendorDiscount)}',
                            ),
                            if (couponId != null) ...[
                              _dividerLine(),
                              _ticketRow('Coupon ID', '$couponId'),
                            ],
                            if ((couponDiscount is num &&
                                    couponDiscount != 0) ||
                                (couponDiscount is String &&
                                    couponDiscount != '0')) ...[
                              _dividerLine(),
                              _ticketRow(
                                'Coupon Discount',
                                '-${_fmtCurrency(couponDiscount)}',
                              ),
                            ],
                            _dividerLine(),
                            _ticketRow(
                              'Final Base Fare',
                              _fmtCurrency(finalBaseFare),
                              isHighlight: true,
                            ),
                            _financeGroupHeader('Taxes & Fees'),
                            // GST is shown only when it was added on top of the fare
                            // (bookings before 1 Dec 2026). Since then the fare already
                            // includes any GST and the server sends 0 here.
                            if ((double.tryParse('$gst5') ?? 0) != 0) ...[
                              _ticketRow('GST (5%)', _fmtCurrency(gst5)),
                              _dividerLine(),
                            ],
                            _ticketRow(
                              'Platform Fee',
                              _fmtCurrency(platformFee),
                            ),
                            if ((insuranceFee is num && insuranceFee != 0) ||
                                (insuranceFee is String &&
                                    insuranceFee != '0' &&
                                    insuranceFee != '0.00')) ...[
                              _dividerLine(),
                              _ticketRow(
                                'Insurance Fee',
                                _fmtCurrency(insuranceFee),
                              ),
                            ],
                            if ((cancelProtectFee is num &&
                                    cancelProtectFee != 0) ||
                                (cancelProtectFee is String &&
                                    cancelProtectFee != '0' &&
                                    cancelProtectFee != '0.00')) ...[
                              _dividerLine(),
                              _ticketRow(
                                'Cancellation Protection Fee',
                                _fmtCurrency(cancelProtectFee),
                              ),
                            ],
                            _financeGroupHeader('Payment Summary'),
                            _ticketRow(
                              'Final Amount',
                              _fmtCurrency(finalAmount),
                              isHighlight: true,
                            ),
                            _dividerLine(),
                            _ticketRow(
                              'Cancellation Policy',
                              _capitalize(cancelPolicy.toString()),
                            ),
                            if (showAdvanceAndRemaining) ...[
                              _dividerLine(),
                              _ticketRow(
                                'Advance Amount',
                                _fmtCurrency(advanceAmt),
                              ),
                              if (amountPaidNow != null) ...[
                                _dividerLine(),
                                _ticketRow(
                                  'Amount Paid Now',
                                  _fmtCurrency(amountPaidNow),
                                  isHighlight: true,
                                ),
                              ],
                              _dividerLine(),
                              _ticketRow(
                                'Remaining Amount',
                                _fmtCurrency(remainingAmt),
                                isHighlight: booking.paymentStatus == 'partial',
                              ),
                            ],
                            _dividerLine(),
                            _ticketRow(
                              'Payment Method',
                              _prettyPaymentMethod(paymentMethod),
                            ),
                            _dividerLine(),
                            _ticketRow(
                              'Payment Status',
                              _getPaymentStatusText(booking.paymentStatus),
                              isHighlight: true,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  SizedBox(height: 1.5.h),
                ],
              ],
            ),
          ),

          SizedBox(height: 1.5.h),

          Padding(
            padding: EdgeInsets.symmetric(horizontal: 1.w),
            child: DottedLine(
              dashColor: _TC.divider,
              dashLength: 3.5.w,
              dashGapLength: 4.w,
              lineThickness: 1.5,
            ),
          ),

          SizedBox(height: 2.5.h),

          // FOOTER
          Padding(
            padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 3.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    '"Not Insta-perfect. But soul-perfect...!!"',
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: AppType.clampFontSize(10.sp),
                      fontWeight: FontWeight.w500,
                      fontStyle: FontStyle.italic,
                      color: _TC.inkLight,
                      height: 1.5,
                    ),
                  ),
                ),
                Image.asset(
                  'assets/images/img/aorbologo.webp',
                  width: 22.w,
                  height: 4.h,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, child) => FadeTransition(
        opacity: _animationController,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.1), end: Offset.zero)
              .animate(
                CurvedAnimation(
                  parent: _animationController,
                  curve: Curves.easeOutCubic,
                ),
              ),
          child: PhysicalShape(
            clipper: TicketClipper(cutoutOffset),
            elevation: 15,
            color: Colors.transparent,
            shadowColor: Colors.black.withValues(alpha: 0.15),
            child: ClipPath(
              clipper: TicketClipper(cutoutOffset),
              child: cardContent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _adCard(int i) =>
      DetailScreenAdSlot(screen: 'booking_details', index: i);

  // ── An organiser's own sale (offline ticket, 24 Nov 2026) ──────────────────
  List<Widget> _offlineBookingRows(BookingHistoryData b, DateTime? bookingDate) => [
        // One ID everywhere: an offline ticket's booking ID (OB2026…) is shown like any booking's.
        if ((b.batch?.tbrId ?? '').isNotEmpty) ...[
          _ticketRow('TBR ID', b.batch!.tbrId!),
          _dividerLine(),
        ],
        _ticketRow('Booking ID', b.bookingNumber ?? 'N/A', isHighlight: true),
        _dividerLine(),
        _ticketRow('Booked with', b.trek?.vendor?.businessName ?? 'Organiser'),
        _dividerLine(),
        _ticketRow(
          'Booking Date',
          bookingDate != null ? DateFormat('E, d MMM yyyy').format(bookingDate) : 'N/A',
        ),
      ];

  Widget _offlinePaymentRows(BookingHistoryData b) {
    final organiser = b.trek?.vendor?.businessName ?? 'the organiser';
    String inr(String? v) =>
        '₹${NumberFormat('#,##,##0', 'en_IN').format(double.tryParse(v ?? '') ?? 0)}';
    final due = double.tryParse(b.remainingAmount ?? '') ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ticketRow('Paid to organiser', inr(b.advanceAmount)),
        if (due > 0) ...[
          _dividerLine(),
          _ticketRow('Due at pickup', inr(b.remainingAmount), isHighlight: true),
        ],
        _dividerLine(),
        _ticketRow('Total', inr(b.finalAmount)),
        Padding(
          padding: EdgeInsets.only(top: 1.h),
          child: Text(
            'Paid directly to $organiser. Aorbo did not take this payment.',
            style: AppType.style(8.sp, color: _TC.inkMid, height: 1.3),
          ),
        ),
      ],
    );
  }

  Widget _offlineOrganiserCard(BookingHistoryData b) {
    final name = b.trek?.vendor?.businessName ?? 'Organiser';
    final phone = (b.trek?.vendor?.phone ?? '').trim();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: BoxDecoration(
                    color: _TC.tealLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.storefront_outlined, size: 5.w, color: _TC.teal),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Booked directly with', style: AppType.style(8.sp, color: _TC.inkMid)),
                      SizedBox(height: 0.2.h),
                      Text(name, style: AppType.style(11.sp, w: FontWeight.w600, color: _TC.ink)),
                      if (phone.isNotEmpty)
                        GestureDetector(
                          onTap: () => launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(' ', ''))),
                          child: Text(phone, style: AppType.style(12.sp, w: FontWeight.w700, color: _TC.brand)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.4.h),
            Container(height: 1, color: _TC.divider),
            SizedBox(height: 1.2.h),
            Text(
              'For any change or cancellation, contact $name directly.',
              style: AppType.style(9.sp, color: _TC.inkMid, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notMyBookingLink(BookingHistoryData b) => Padding(
        padding: EdgeInsets.only(top: 1.2.h),
        child: Center(
          child: TextButton(
            onPressed: () => _confirmNotMine(b),
            child: Text(
              'Not my booking',
              style: AppType.style(9.sp,
                  w: FontWeight.w600, color: _TC.inkMid, decoration: TextDecoration.underline),
            ),
          ),
        ),
      );

  void _confirmNotMine(BookingHistoryData b) {
    final organiser = b.trek?.vendor?.businessName ?? 'the organiser';
    Get.bottomSheet(
      Container(
        padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 3.h),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Not your booking?', style: AppType.style(13.sp, w: FontWeight.w700, color: _TC.ink)),
            SizedBox(height: 1.h),
            Text(
              'We will hide it from your account and tell $organiser the phone number may be wrong.',
              style: AppType.style(9.sp, color: _TC.inkMid, height: 1.35),
            ),
            SizedBox(height: 2.4.h),
            Row(
              children: [
                Expanded(child: _buildActionButton(Icons.close_rounded, 'Keep it', onTap: Get.back)),
                SizedBox(width: 3.w),
                Expanded(
                  child: _buildActionButton(Icons.visibility_off_outlined, 'Hide it', onTap: () async {
                    Get.back();
                    final number = b.bookingNumber;
                    if (number == null) return;
                    if (kOfflineTicketPreview && offlineTicketSampleFor(number) != null) {
                      if (Get.context != null) {
                        CustomSnackBar.show(Get.context!, message: 'Sample: this ticket would be hidden.');
                      }
                      return;
                    }
                    final message = await _dashboardC.hideOfflineTicket(number);
                    if (Get.context == null) return;
                    if (message == null) {
                      CustomSnackBar.show(Get.context!, message: 'Could not update this booking. Please try again.');
                      return;
                    }
                    Get.back(); // leave the hidden booking
                    CustomSnackBar.show(Get.context!, message: message);
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dividerLine() => Container(
    height: 1,
    margin: EdgeInsets.symmetric(vertical: 0.3.h),
    color: _TC.divider,
  );

  TextStyle _tableHeaderStyle() => AppType.style(
    8.sp,
    w: FontWeight.w600,
    color: _TC.inkMid,
    letterSpacing: 0.4,
  );

  Widget _buildActionButton(
    IconData icon,
    String label, {
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _TC.divider),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: _TC.accent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 5.w, color: Colors.white),
            ),
            SizedBox(height: 0.8.h),
            Text(
              label,
              style: AppType.style(9.sp, w: FontWeight.w600, color: _TC.ink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRefundTrackerCard(BookingHistoryData booking) {
    return Obx(() {
      final result = _trekC.refundStatusObserver.value;

      RefundStatusData? statusData;
      result.maybeWhen(success: (m) => statusData = m?.data, orElse: () {});

      final isPolling = result.maybeWhen(
        loading: (_) => true,
        orElse: () => false,
      );

      final bool isProcessed = statusData?.isProcessed ?? false;
      final bool isFailed = statusData?.isFailed ?? false;

      String statusText;
      String statusSubText;
      Color statusColor;
      Color statusBg;
      IconData statusIcon;

      if (isFailed) {
        statusText = 'Refund Failed';
        statusSubText =
            statusData?.refundFailureReason ??
            'Please contact support for help.';
        statusColor = _TC.red;
        statusBg = _TC.redLight;
        statusIcon = Icons.error_outline_rounded;
      } else if (isProcessed) {
        statusText = 'Refund Credited';
        statusSubText =
            statusData?.statusMessage ??
            'Your refund has been credited to your account.';
        statusColor = _TC.teal;
        statusBg = _TC.tealLight;
        statusIcon = Icons.check_circle_rounded;
      } else if (statusData?.refundStatus == 'processing' ||
          statusData?.refundStatus == 'initiated') {
        statusText = 'Refund Processing';
        statusSubText =
            statusData?.statusMessage ?? 'Your bank is processing the refund.';
        statusColor = _TC.brand;
        statusBg = _TC.brandLight;
        statusIcon = Icons.sync_rounded;
      } else if (statusData != null && statusData!.refundApplicable == false) {
        statusText = 'No Refund Applicable';
        statusSubText =
            statusData?.statusMessage ??
            'This cancellation is not eligible for a refund per the policy terms.';
        statusColor = _TC.inkMid;
        statusBg = const Color(0xFFF1F5F9);
        statusIcon = Icons.info_outline_rounded;
      } else {
        statusText = isPolling ? 'Checking Refund Status...' : 'Refund Pending';
        statusSubText = 'We are checking your refund status.';
        statusColor = _TC.inkMid;
        statusBg = const Color(0xFFF1F5F9);
        statusIcon = Icons.hourglass_top_rounded;
      }

      return Container(
        margin: EdgeInsets.symmetric(horizontal: 4.w),
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: _TC.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isFailed
                ? _TC.red.withValues(alpha: 0.25)
                : isProcessed
                ? _TC.teal.withValues(alpha: 0.25)
                : _TC.divider,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9.w,
                  height: 9.w,
                  decoration: BoxDecoration(
                    color: _TC.accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.account_balance_wallet_outlined,
                    color: Colors.white,
                    size: 4.5.w,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    'Refund Tracker',
                    style: AppType.style(
                      13.sp,
                      w: FontWeight.w700,
                      color: _TC.ink,
                    ),
                  ),
                ),
                if (isPolling && !isProcessed && !isFailed)
                  SizedBox(
                    width: 4.w,
                    height: 4.w,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _TC.brand,
                    ),
                  ),
                if (isProcessed)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.5.w,
                      vertical: 0.4.h,
                    ),
                    decoration: BoxDecoration(
                      color: _TC.tealLight,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'COMPLETED',
                      style: AppType.style(
                        7.sp,
                        w: FontWeight.w800,
                        color: _TC.teal,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 2.h),
            Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: statusBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(statusIcon, color: statusColor, size: 5.w),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          statusText,
                          style: AppType.style(
                            11.sp,
                            w: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                        SizedBox(height: 0.3.h),
                        Text(
                          statusSubText,
                          style: AppType.style(
                            8.sp,
                            color: _TC.inkMid,
                            height: 1.4,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (statusData?.refundAmount != null) ...[
              SizedBox(height: 1.5.h),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Refund Amount',
                    style: AppType.style(10.sp, color: _TC.inkMid),
                  ),
                  Text(
                    '₹ ${statusData?.refundAmount?.toStringAsFixed(2)}',
                    style: AppType.style(
                      12.sp,
                      w: FontWeight.w700,
                      color: _TC.ink,
                    ),
                  ),
                ],
              ),
            ],
            if (statusData?.refundSpeed != null &&
                !isProcessed &&
                !isFailed) ...[
              SizedBox(height: 1.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color:
                      (statusData?.refundSpeed == 'instant'
                              ? _TC.teal
                              : _TC.amber)
                          .withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      statusData?.refundSpeed == 'instant'
                          ? Icons.bolt_rounded
                          : Icons.schedule_outlined,
                      size: 3.8.w,
                      color: statusData?.refundSpeed == 'instant'
                          ? _TC.teal
                          : _TC.amber,
                    ),
                    SizedBox(width: 2.w),
                    Expanded(
                      child: Text(
                        // One refund-time promise everywhere (owner, 2 Oct 2026): never
                        // "within minutes", even when the gateway refunds instantly.
                        'Refund started — usually reaches you in 5–7 business days',
                        style: AppType.style(
                          8.sp,
                          w: FontWeight.w500,
                          color: statusData?.refundSpeed == 'instant'
                              ? _TC.teal
                              : _TC.amber,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (isProcessed && statusData?.refundProcessedAt != null) ...[
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Icon(
                    Icons.event_available_rounded,
                    size: 3.8.w,
                    color: _TC.teal,
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    'Credited on ${_formatSettledAt(statusData?.refundProcessedAt)}',
                    style: AppType.style(
                      9.sp,
                      w: FontWeight.w600,
                      color: _TC.teal,
                    ),
                  ),
                ],
              ),
            ],
            if (isFailed) ...[
              SizedBox(height: 1.2.h),
              GestureDetector(
                onTap: () {
                  CustomSnackBar.show(
                    context,
                    message: 'Please contact support for refund assistance.',
                  );
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: _TC.redLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _TC.red.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.support_agent_rounded,
                        size: 4.w,
                        color: _TC.red,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        'Contact Support',
                        style: AppType.style(
                          10.sp,
                          w: FontWeight.w700,
                          color: _TC.red,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            SizedBox(height: 1.5.h),
            Container(height: 1, color: _TC.divider),
            SizedBox(height: 1.5.h),
            GestureDetector(
              onTap: () => _showRefundStatusSheet(context),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
                decoration: BoxDecoration(
                  color: _TC.brandLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.track_changes_rounded,
                      size: 4.w,
                      color: _TC.brand,
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      'Track Refund',
                      style: AppType.style(
                        11.sp,
                        w: FontWeight.w700,
                        color: _TC.brand,
                      ),
                    ),
                    SizedBox(width: 1.w),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 4.w,
                      color: _TC.brand,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  void _showRefundStatusSheet(BuildContext context) {
    FirebaseCrashlytics.instance.log(
      'Popup: Refund status sheet (upcoming booking)',
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: _TC.cardBg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
        ),
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        child: Obx(() {
          final result = _trekC.refundStatusObserver.value;

          RefundStatusData? statusData;
          result.maybeWhen(success: (m) => statusData = m?.data, orElse: () {});

          final isPolling = result.maybeWhen(
            loading: (_) => true,
            orElse: () => false,
          );

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 10.w,
                  height: 0.5.h,
                  decoration: BoxDecoration(
                    color: _TC.inkLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              SizedBox(height: 2.h),
              Row(
                children: [
                  Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: BoxDecoration(
                      color: _TC.accent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.account_balance_wallet_outlined,
                      color: Colors.white,
                      size: 4.5.w,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Text(
                    'Refund Status',
                    style: AppType.style(
                      14.sp,
                      w: FontWeight.w700,
                      color: _TC.ink,
                    ),
                  ),
                  const Spacer(),
                  if (isPolling)
                    SizedBox(
                      width: 4.w,
                      height: 4.w,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _TC.brand,
                      ),
                    ),
                ],
              ),
              SizedBox(height: 2.h),
              if (isPolling && statusData == null)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 4.h),
                  child: const Center(child: CircularProgressIndicator()),
                )
              else if (statusData != null &&
                  statusData!.refundApplicable == false)
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 3.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: _TC.inkMid,
                        size: 5.w,
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: Text(
                          statusData?.statusMessage ??
                              'This cancellation is not eligible for a refund per the policy terms.',
                          style: AppType.style(11.sp, color: _TC.inkMid),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _buildStatusStep(
                  'Cancellation Confirmed',
                  true,
                  Icons.check_circle_rounded,
                ),
                _buildStatusConnector(true),
                _buildStatusStep(
                  'Refund Initiated',
                  statusData?.refundStatus != null,
                  Icons.currency_rupee_rounded,
                ),
                _buildStatusConnector(statusData?.refundStatus != null),
                _buildStatusStep(
                  'Being Processed by Bank',
                  statusData?.refundStatus == 'processing' ||
                      statusData?.refundStatus == 'processed',
                  Icons.account_balance_rounded,
                ),
                _buildStatusConnector(
                  statusData?.refundStatus == 'processing' ||
                      statusData?.refundStatus == 'processed',
                ),
                _buildStatusStep(
                  (statusData?.isProcessed ?? false)
                      ? 'Credited — ${_formatSettledAt(statusData?.refundProcessedAt)}'
                      : (statusData?.isFailed ?? false)
                      ? 'Failed — Contact Support'
                      : 'Awaiting Credit',
                  statusData?.isProcessed ?? false,
                  (statusData?.isFailed ?? false)
                      ? Icons.error_outline_rounded
                      : Icons.done_all_rounded,
                  isFailed: statusData?.isFailed ?? false,
                ),
                SizedBox(height: 2.5.h),
                if (statusData?.statusMessage != null)
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.2.h,
                    ),
                    decoration: BoxDecoration(
                      color: (statusData?.isFailed ?? false)
                          ? _TC.redLight
                          : (statusData?.isProcessed ?? false)
                          ? _TC.tealLight
                          : _TC.brandLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          (statusData?.isFailed ?? false)
                              ? Icons.info_outline_rounded
                              : (statusData?.isProcessed ?? false)
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 4.w,
                          color: (statusData?.isFailed ?? false)
                              ? _TC.red
                              : (statusData?.isProcessed ?? false)
                              ? _TC.teal
                              : _TC.brand,
                        ),
                        SizedBox(width: 2.w),
                        Expanded(
                          child: Text(
                            statusData?.statusMessage ??
                                'Checking refund status...',
                            style: AppType.style(
                              9.sp,
                              color: (statusData?.isFailed ?? false)
                                  ? _TC.red
                                  : (statusData?.isProcessed ?? false)
                                  ? _TC.teal
                                  : _TC.inkMid,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (statusData?.refundSpeed != null) ...[
                  SizedBox(height: 1.h),
                  Row(
                    children: [
                      Icon(
                        statusData?.refundSpeed == 'instant'
                            ? Icons.bolt_rounded
                            : Icons.schedule_outlined,
                        size: 3.8.w,
                        color: statusData?.refundSpeed == 'instant'
                            ? _TC.teal
                            : _TC.amber,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        'Usually reaches you in 5–7 business days',
                        style: AppType.style(9.sp, color: _TC.inkMid),
                      ),
                    ],
                  ),
                ],
                SizedBox(height: 2.h),
                SizedBox(
                  width: double.infinity,
                  height: 5.h,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: _TC.brand.withValues(alpha: 0.3)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      'Close',
                      style: AppType.style(
                        12.sp,
                        w: FontWeight.w600,
                        color: _TC.brand,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        }),
      ),
    );
  }

  Widget _buildStatusStep(
    String label,
    bool done,
    IconData icon, {
    bool isFailed = false,
  }) {
    final color = isFailed
        ? _TC.red
        : done
        ? _TC.teal
        : _TC.inkLight;

    return Row(
      children: [
        Container(
          width: 10.w,
          height: 10.w,
          decoration: BoxDecoration(
            color: isFailed
                ? _TC.redLight
                : done
                ? _TC.tealLight
                : const Color(0xFFF1F5F9),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 5.w, color: color),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Text(
            label,
            style: AppType.style(
              11.sp,
              w: done ? FontWeight.w600 : FontWeight.w400,
              color: isFailed
                  ? _TC.red
                  : done
                  ? _TC.ink
                  : _TC.inkLight,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusConnector(bool active) {
    return Padding(
      padding: EdgeInsets.only(left: 4.5.w),
      child: Container(
        width: 1,
        height: 2.5.h,
        color: active ? _TC.teal.withValues(alpha: 0.4) : _TC.divider,
      ),
    );
  }

  String _formatSettledAt(String? iso) {
    if (iso == null || iso.isEmpty) return '';

    final ist = ISTDateUtils.toIST(iso);
    if (ist == null) return '';

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return '${months[ist.month - 1]} ${ist.day}, ${ist.year}';
  }

  // ── STATIC REVIEWED CONTAINER ───────────────────────────────────────────
  Widget _buildReviewedContainer(BookingHistoryData booking) {
    // ✅ FIXED: use actual rating from detail/history fallback.
    final double currentRating = _getRatingValue(booking);

    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(horizontal: 4.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _TC.teal.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: _TC.tealLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.star_rounded, color: _TC.teal, size: 5.w),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You rated this trek',
                  style: AppType.style(
                    11.sp,
                    w: FontWeight.w700,
                    color: _TC.ink,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  'Thanks for your feedback!',
                  style: AppType.style(8.sp, color: _TC.inkMid),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(5, (i) {
              return Icon(
                i < currentRating.round()
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                size: 5.w,
                color: _TC.gold,
              );
            }),
          ),
          SizedBox(width: 2.w),
          Text(
            currentRating.toStringAsFixed(1),
            style: AppType.style(11.sp, w: FontWeight.w700, color: _TC.teal),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingRatingButton({required BookingHistoryData bookingData}) {
    // If already reviewed, we show a static container in the list instead of the floating button.
    if (_isRated(bookingData)) return const SizedBox.shrink();

    // Rating UI exists ONLY for completed treks (arrival done, not cancelled).
    if (!_isTrekCompleted(bookingData)) return const SizedBox.shrink();

    final bool isReviewed = _isRated(bookingData);

    // ✅ FIXED: use actual rating from detail/history fallback.
    final double currentRating = _getRatingValue(bookingData);

    final Color primary = isReviewed
        ? const Color(0xFF0F766E)
        : const Color(0xFF1E3A8A);

    final Widget panel = ClipRect(
      child: SizeTransition(
        sizeFactor: _ratingPanelAnim,
        axisAlignment: 1.0,
        child: FadeTransition(
          opacity: _ratingPanelAnim,
          child: Padding(
            padding: EdgeInsets.only(bottom: 1.2.h),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: primary.withValues(alpha: 0.08)),
                boxShadow: [
                  BoxShadow(
                    color: primary.withValues(alpha: 0.10),
                    blurRadius: 26,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(4.5.w, 2.0.h, 4.5.w, 2.0.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 11.w,
                          height: 11.w,
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            isReviewed
                                ? Icons.verified_rounded
                                : Icons.star_rounded,
                            color: primary,
                            size: 5.5.w,
                          ),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isReviewed
                                    ? 'You rated this trek'
                                    : 'Rate your trek',
                                style: AppType.style(
                                  12.sp,
                                  w: FontWeight.w800,
                                  color: _TC.ink,
                                ),
                              ),
                              SizedBox(height: 0.35.h),
                              Text(
                                isReviewed
                                    ? 'Ratings cannot be changed once submitted'
                                    : 'Help other trekkers with your experience',
                                style: AppType.style(
                                  8.sp,
                                  w: FontWeight.w500,
                                  color: _TC.inkMid,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: _hideRatingPanel,
                          child: Container(
                            width: 8.5.w,
                            height: 8.5.w,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: _TC.divider),
                            ),
                            child: Icon(
                              Icons.close_rounded,
                              size: 4.4.w,
                              color: _TC.inkMid,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.6.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.3.h,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: primary.withValues(alpha: 0.06),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isReviewed
                                      ? 'Your rating'
                                      : 'Tap a star to rate',
                                  style: AppType.style(
                                    10.sp,
                                    w: FontWeight.w700,
                                    color: _TC.ink,
                                  ),
                                ),
                                SizedBox(height: 0.2.h),
                                Text(
                                  isReviewed
                                      ? '${currentRating.toStringAsFixed(1)} / 5.0'
                                      : 'Your feedback helps other trekkers',
                                  style: AppType.style(8.sp, color: _TC.inkMid),
                                ),
                              ],
                            ),
                          ),
                          AnimatedRatingStars(
                            key: ValueKey('stars_${isReviewed}_$currentRating'),
                            initialRating: currentRating,
                            readOnly: isReviewed,
                            onChanged: (rating) {
                              if (!isReviewed) {
                                _openRateReview(bookingData, rating);
                              }
                            },
                            filledColor: AppColors.gold,
                            displayRatingValue: false,
                            interactiveTooltips: true,
                            customFilledIcon: Icons.star_rounded,
                            customHalfFilledIcon: Icons.star_half_rounded,
                            customEmptyIcon: Icons.star_border_rounded,
                            starSize: 7.5.w,
                            animationDuration: const Duration(
                              milliseconds: 450,
                            ),
                            animationCurve: Curves.easeOutBack,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final Widget button = GestureDetector(
      onTapDown: (_) => setState(() => _isFabPressed = true),
      onTapUp: (_) => setState(() => _isFabPressed = false),
      onTapCancel: () => setState(() => _isFabPressed = false),
      onTap: _ratingPanelVisible ? _hideRatingPanel : _showRatingPanel,
      child: AnimatedScale(
        scale: _isFabPressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          height: 7.8.h,
          width: 88.w,
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: LinearGradient(
              colors: isReviewed
                  ? const [AppColors.surface, Color(0xFFF0FDFA)]
                  : const [AppColors.surface, Color(0xFFF6F9FF)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(
              color: isReviewed
                  ? const Color(0xFF14B8A6).withValues(alpha: 0.18)
                  : const Color(0xFF3B82F6).withValues(alpha: 0.18),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: isReviewed
                    ? const Color(0xFF14B8A6).withValues(alpha: 0.10)
                    : const Color(0xFF3B82F6).withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isReviewed
                        ? const [Color(0xFF0F766E), Color(0xFF14B8A6)]
                        : const [AppColors.inkStrong, Color(0xFF3B82F6)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Icon(
                    isReviewed ? Icons.star_rounded : Icons.star_border_rounded,
                    color: Colors.white,
                    size: 5.8.w,
                  ),
                ),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isReviewed
                          ? 'You Rated ${currentRating.toStringAsFixed(1)} ★'
                          : 'Rate Your Trek',
                      style: AppType.style(
                        11.sp,
                        w: FontWeight.w800,
                        color: _TC.ink,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      isReviewed
                          ? 'Tap to view your rating'
                          : 'Help other trekkers discover',
                      style: AppType.style(
                        7.sp,
                        w: FontWeight.w500,
                        color: _TC.inkMid,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                width: 8.5.w,
                height: 8.5.w,
                decoration: BoxDecoration(
                  color:
                      (isReviewed
                              ? const Color(0xFF14B8A6)
                              : const Color(0xFF3B82F6))
                          .withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: AnimatedRotation(
                  turns: _ratingPanelVisible ? 0.5 : 0,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: isReviewed
                        ? const Color(0xFF0F766E)
                        : const Color(0xFF1E3A8A),
                    size: 5.2.w,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [if (_ratingPanelVisible) panel, button],
    );
  }

  Widget _buildDisputeCard({required List<Disputes> disputeData}) {
    return Container(
      margin: EdgeInsets.only(bottom: 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: CommonColors.appRedColor.withValues(alpha: 0.25),
        ),
        boxShadow: [
          BoxShadow(
            color: CommonColors.appRedColor.withValues(alpha: 0.07),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: CommonColors.appRedColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: CommonColors.appRedColor,
                  size: 5.w,
                ),
              ),
              SizedBox(width: 3.w),
              Text(
                'Dispute Details',
                style: AppType.style(13.sp, w: FontWeight.w700, color: _TC.ink),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          ...disputeData.map(
            (dispute) => Column(
              children: [
                _buildDisputeInfoRow('Status', dispute.status ?? 'N/A'),
                _dividerLine(),
                _buildDisputeInfoRow(
                  'Disputed Amount',
                  '₹${dispute.disputedAmount ?? 0}',
                ),
                _dividerLine(),
                _buildDisputeInfoRow('Issue Type', dispute.issueType ?? 'N/A'),
                _dividerLine(),
                _buildDisputeInfoRow('Priority', dispute.priority ?? 'N/A'),
                SizedBox(height: 1.5.h),
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(3.w),
                  decoration: BoxDecoration(
                    color: CommonColors.appRedColor.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Your dispute is being reviewed by our support team. We will update you soon.',
                    textAlign: TextAlign.center,
                    style: AppType.style(
                      8.sp,
                      w: FontWeight.w500,
                      color: CommonColors.appRedColor,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisputeInfoRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.7.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppType.style(9.sp, color: _TC.inkMid)),
          Text(
            value,
            style: AppType.style(9.sp, w: FontWeight.w600, color: _TC.ink),
          ),
        ],
      ),
    );
  }

  /// Pull-to-refresh: reload, keeping the booking on screen meanwhile.
  Future<void> _reloadBooking() => _dashboardC.reloadBookingDetail(
        bookingId: widget.bookingId ?? '0',
      );

  /// Couldn't load the booking (offline, server trouble): the reason and a
  /// Retry button, instead of a shimmer that never ends.
  Widget _buildLoadError(String message) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 48, color: _TC.inkMid),
            SizedBox(height: 2.h),
            Text(
              bookingDetailsLoadError,
              textAlign: TextAlign.center,
              style: AppType.style(FontSize.s14, w: FontWeight.w700, color: _TC.ink),
            ),
            if (message != bookingDetailsLoadError) ...[
              SizedBox(height: 1.h),
              Text(
                message,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppType.style(FontSize.s11, color: _TC.inkMid, height: 1.4),
              ),
            ],
            SizedBox(height: 3.h),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () => _dashboardC.getBookingDetail(
                  bookingId: widget.bookingId ?? '0',
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.forest,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerLoading() {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            height: 70.h,
            decoration: BoxDecoration(
              color: CommonColors.greyColorEBEBEB,
              borderRadius: BorderRadius.circular(20),
            ),
          ).withShimmerAi(loading: true),
          SizedBox(height: 2.h),
          Container(
            width: double.infinity,
            height: 20.h,
            decoration: BoxDecoration(
              color: CommonColors.greyColorEBEBEB,
              borderRadius: BorderRadius.circular(16),
            ),
          ).withShimmerAi(loading: true),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Sizer(
      builder: (context, orientation, deviceType) {
        return Scaffold(
          backgroundColor: _TC.bg,
          appBar: AppBar(
            backgroundColor: AppColors.surface,
            scrolledUnderElevation: 0,
            elevation: 0,
            automaticallyImplyLeading: true,
            iconTheme: const IconThemeData(color: _TC.ink),
            centerTitle: false,
            title: Text(
              'Booking Details',
              style: AppType.style(15.sp, w: FontWeight.w700, color: _TC.ink),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Container(height: 1, color: _TC.divider),
            ),
          ),
          body: Obx(() {
            final isLoading = _dashboardC.bookingDetailsObserver.value
                .maybeWhen(loading: (_) => true, orElse: () => false);

            final booking = _dashboardC.bookingDetailsObserver.value.maybeWhen(
              success: (r) => (r as BookingDetailsResponseModel).data,
              orElse: () => null,
            );

            final status = booking?.status;

            if (isLoading) return _buildShimmerLoading();

            // Scan D9: offline / failed load -> say so, with Retry (never an
            // endless shimmer, never an empty ticket).
            final loadError = _dashboardC.bookingDetailsObserver.value.maybeWhen(
              error: (message) => message,
              orElse: () => null,
            );
            if (booking == null && loadError != null) {
              return _buildLoadError(loadError);
            }

            final bool isRated = _isRated(booking);

            final bool showRatingFab =
                booking != null &&
                _isTrekCompleted(booking) &&
                !isRated &&
                canRateOnAorbo(booking);

            // ── Cancel eligibility ────────────────────────────────────────────
            // Cancellation is allowed ONLY when:
            //   • status is upcoming / confirmed / booked
            //   • backend `canCancel` flag allows it (this detail reply's,
            //     else the same booking in the list, else allowed)
            //   • the trek is NOT ongoing (currently in progress)
            //   • the trek is NOT completed (arrival date passed)
            final bool statusAllowsCancel =
                booking != null &&
                // An organiser's own sale is cancelled with the organiser (24 Nov 2026).
                !isOfflineTicket(booking) &&
                (status == 'upcoming' ||
                    status == 'confirmed' ||
                    status == 'booked') &&
                !_isTrekOngoing(booking) &&
                !_isTrekCompleted(booking);
            final CancelEligibility? cancelEligibility = booking == null
                ? null
                : resolveCancelEligibility(
                    detail: booking,
                    listItem: _listBookingFor(booking.id),
                  );
            final bool canCancelBooking =
                statusAllowsCancel && (cancelEligibility?.allowed ?? true);
            // Why the Cancel button is missing (e.g. the departure lock).
            final String? cancelBlockedMessage =
                statusAllowsCancel && cancelEligibility?.allowed == false
                    ? cancelEligibility?.message
                    : null;

            return Stack(
              children: [
                RefreshIndicator(
                  onRefresh: _reloadBooking,
                  color: AppColors.forest,
                  child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.only(bottom: showRatingFab ? 18.h : 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(height: 2.h),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.w),
                        child: _buildTicketCard(booking),
                      ),
                      if (status == 'cancelled' &&
                          booking != null &&
                          !isOfflineTicket(booking)) ...[
                        SizedBox(height: 2.5.h),
                        _buildRefundTrackerCard(booking),
                      ],

                      _adCard(0),

                      // ── STATIC RATING CONTAINER ──
                      if (booking != null &&
                          isRated &&
                          _isTrekCompleted(booking)) ...[
                        SizedBox(height: 2.5.h),
                        _buildReviewedContainer(booking),
                      ],

                      SizedBox(height: 2.5.h),

                      if (isOfflineTicket(booking))
                        _offlineOrganiserCard(booking!)
                      else
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.w),
                        child: Container(
                          padding: EdgeInsets.all(4.w),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 10.w,
                                height: 10.w,
                                decoration: BoxDecoration(
                                  color: _TC.tealLight,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.phone_outlined,
                                  size: 5.w,
                                  color: _TC.teal,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Trek details via contact',
                                      style: AppType.style(
                                        8.sp,
                                        color: _TC.inkMid,
                                      ),
                                    ),
                                    SizedBox(height: 0.2.h),
                                    if (booking?.trek?.captainName != null)
                                      Text(
                                        booking?.trek?.captainName ?? '',
                                        style: AppType.style(
                                          11.sp,
                                          w: FontWeight.w600,
                                          color: _TC.ink,
                                        ),
                                      ),
                                    if (booking?.trek?.captainPhone != null)
                                      Text(
                                        booking?.trek?.captainPhone ?? '',
                                        style: AppType.style(
                                          12.sp,
                                          w: FontWeight.w700,
                                          color: _TC.brand,
                                        ),
                                      )
                                    else
                                      Text(
                                        'Contact number not available',
                                        style: AppType.style(
                                          9.sp,
                                          color: _TC.inkMid,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      _adCard(1),

                      SizedBox(height: 2.5.h),

                      // Action buttons
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.w),
                        child: Row(
                          children: [
                            if (!isOfflineTicket(booking))
                            Expanded(
                              child: _buildActionButton(
                                Icons.confirmation_number_outlined,
                                'Ticket',
                                onTap: () => _handleTicketDownload(booking),
                              ),
                            ),
                            if (canCancelBooking) ...[
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _buildActionButton(
                                  Icons.cancel_outlined,
                                  'Cancel',
                                  onTap: () async {
                                    String? bookingId = booking?.id?.toString();

                                    if (bookingId != null) {
                                      final message = await _trekC
                                          .fetchCancellationDetails(bookingId);

                                      if (message != null) {
                                        SchedulerBinding.instance
                                            .addPostFrameCallback((_) {
                                              CustomSnackBar.show(
                                                context,
                                                message: message,
                                              );
                                            });

                                        return;
                                      }
                                    }

                                    Get.toNamed(
                                      '/bookingscancel',
                                      arguments: booking,
                                    );
                                  },
                                ),
                              ),
                            ],
                            if (!isOfflineTicket(booking))
                              SizedBox(width: 3.w),
                            Expanded(
                              child: _buildActionButton(
                                Icons.share_outlined,
                                'Share',
                                onTap: () => _handleShare(booking),
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (isOfflineTicket(booking)) _notMyBookingLink(booking!),

                      if (cancelBlockedMessage != null)
                        Padding(
                          padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: FontSize.s12,
                                color: _TC.inkMid,
                              ),
                              SizedBox(width: 1.5.w),
                              Expanded(
                                child: Text(
                                  cancelBlockedMessage,
                                  style: AppType.style(
                                    FontSize.s9,
                                    color: _TC.inkMid,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      SizedBox(height: 2.5.h),

                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.w),
                        child: GestureDetector(
                          // The FAQs live on the Help screen (this used to
                          // be a dead "FAQ coming soon" toast).
                          onTap: () => Get.toNamed('/help'),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 1.8.h,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: _TC.divider),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 10.w,
                                  height: 10.w,
                                  decoration: BoxDecoration(
                                    color: _TC.brandLight,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.help_outline_rounded,
                                    size: 5.w,
                                    color: _TC.brand,
                                  ),
                                ),
                                SizedBox(width: 3.w),
                                Expanded(
                                  child: Text(
                                    'Frequently Asked Questions',
                                    style: AppType.style(
                                      11.sp,
                                      w: FontWeight.w600,
                                      color: _TC.ink,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  size: 4.w,
                                  color: _TC.inkLight,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      if (_dashboardC.disputeDetailDataList.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.fromLTRB(4.w, 2.5.h, 4.w, 0),
                          child: Obx(
                            () => _buildDisputeCard(
                              disputeData: _dashboardC.disputeDetailDataList,
                            ),
                          ),
                        ),

                      _adCard(2),

                      SizedBox(height: 2.h),

                      Padding(
                        padding: EdgeInsets.fromLTRB(6.w, 2.h, 6.w, 5.h),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Go Beyond,\nExplore More!',
                              style: GoogleFonts.sourceSerif4(
                                fontSize: AppType.clampFontSize(28.sp),
                                fontWeight: FontWeight.bold,
                                color: AppColors.divider,
                                height: 1.2,
                              ),
                            ),
                            SizedBox(height: 1.h),
                            RichText(
                              text: TextSpan(
                                style: AppType.style(
                                  10.sp,
                                  color: _TC.inkLight,
                                ),
                                children: [
                                  const TextSpan(text: 'Crafted with passion '),
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Icon(
                                      Icons.favorite,
                                      color: CommonColors.red_B52424,
                                      size: 10.sp,
                                    ),
                                  ),
                                  const TextSpan(
                                    text: '\nrooted in Hyderabad.',
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ),

                if (showRatingFab)
                  Positioned(
                    left: 4.w,
                    right: 4.w,
                    bottom: 3.h,
                    child: _buildFloatingRatingButton(bookingData: booking!),
                  ),

                Obx(
                  () => _trekC.cancellationDetailsResponseObserver.value
                      .maybeWhen(
                        loading: (_) => Container(
                          color: CommonColors.grey400,
                          child: Center(
                            child: CircularProgressIndicator(
                              color: CommonColors.blueColor,
                            ),
                          ),
                        ),
                        orElse: () => const SizedBox(),
                      ),
                ),
              ],
            );
          }),
        );
      },
    );
  }
}
