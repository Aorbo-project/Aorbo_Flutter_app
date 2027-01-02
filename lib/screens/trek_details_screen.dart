import 'package:arobo_app/utils/route_stop_tags.dart';
import 'package:arobo_app/controller/dashboard_controller.dart';
import 'package:arobo_app/controller/trek_controller.dart';
import 'package:arobo_app/controller/user_controller.dart';
import 'package:arobo_app/services/analytics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';
import '../freezed_models/treks/trek_detail_model.dart';
import '../freezed_models/treks/treks_model_data.dart';
import '../utils/common_colors.dart';
import '../utils/common_images.dart';
import '../utils/common_trek_details_bar.dart';
import '../utils/common_btn.dart';
import '../widgets/cancellation_policy_widget.dart';
import '../utils/ist_date_utils.dart';
import '../utils/custom_snackbar.dart';
import '../services/app_feedback.dart';
import '../share/trek_link.dart';
import '../share/trek_share.dart';
import '../widgets/google_rating_box.dart';
import '../repository/repository.dart';
import '../repository/network_url.dart';
import 'package:arobo_app/theme/app_tokens.dart';
import 'package:arobo_app/theme/app_typography.dart';
import 'package:arobo_app/widgets/pickup_pin.dart';
import 'package:arobo_app/utils/policy_points.dart';
import 'package:arobo_app/utils/city_price.dart';
import 'package:arobo_app/utils/fare_text.dart';
import 'package:arobo_app/utils/trek_discount.dart';
import 'package:arobo_app/utils/trek_departure.dart';
import '../widgets/trek_page/trek_page_parts.dart';

// One entry per distinct boarding CITY (not per stage — two boarding stages
// in the same city are still a single choice for the customer). Shared by
// TrekRouteTab's picker and _TrekDetailsScreenState's "Continue" guard so
// the two can never disagree on whether a selection is required.
Map<int, TrekStages> boardingCitiesFor(List<TrekStages>? trekStages) {
  final Map<int, TrekStages> result = {};
  for (final s in trekStages ?? <TrekStages>[]) {
    if (s.isBoardingPoint == true &&
        s.cityId != null &&
        !result.containsKey(s.cityId)) {
      result[s.cityId!] = s;
    }
  }
  return result;
}

// ─────────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────────
class _C {
  static const bg = CommonColors.offWhiteColor;
  static const cardBg = CommonColors.whiteColor;
  static const ink = CommonColors.blackColor;
  static const inkMid = CommonColors.cFF6B7280;
  static const inkLight = CommonColors.grey_AEAEAE;
  static const brand = AppColors.forest;
  static const brandDeep = AppColors.forestDeep;
  static const teal = CommonColors.cFF0F7B6C;
  static const tealSoft = CommonColors.cFFE6F5F3;
  static const iconBadge = CommonColors.cFF111827;
  static const divider = CommonColors.trekroutecolorlight;
  static const shadow = CommonColors.c0A000000;
  static const routeLine = CommonColors.trekroutecolorlight;
  static const softTint = Color(0xFFF8F9FF);
  static const danger = CommonColors.cFFDC2626;
  static const ctaGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brandDeep, brand],
  );
}

// ─────────────────────────────────────────────
//  STICKY HEADER DELEGATE
// ─────────────────────────────────────────────
class _StickyTrekDetailsBarDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  _StickyTrekDetailsBarDelegate({required this.child});

  @override
  double get minExtent => 6.5.h;
  @override
  double get maxExtent => 6.5.h;
  @override
  bool shouldRebuild(_StickyTrekDetailsBarDelegate o) => true;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      child;
}

// ─────────────────────────────────────────────
//  TREK DETAILS SCREEN
// ─────────────────────────────────────────────
class TrekDetailsScreen extends StatefulWidget {
  final TrekData? trek;

  /// Opened from a shared link before login (lib/share/trek_share.dart):
  /// Continue leads to login, and Back returns to it.
  final bool guest;

  /// Back from login after Continue: go straight on to the booking.
  final bool autoContinue;

  const TrekDetailsScreen({
    super.key,
    required this.trek,
    this.guest = false,
    this.autoContinue = false,
  });

  @override
  State<TrekDetailsScreen> createState() => _TrekDetailsScreenState();
}

class _TrekDetailsScreenState extends State<TrekDetailsScreen> {
  final TrekController _trekC = Get.find<TrekController>();
  final DashboardController _dashboardC = Get.find<DashboardController>();
  final UserController _userC = Get.find<UserController>();

  final ScrollController _scrollController = ScrollController();
  final List<GlobalKey> _sectionKeys = List.generate(8, (index) => GlobalKey());
  final GlobalKey _tabBarKey = GlobalKey();

  final ValueNotifier<int> _selectedTabIndex = ValueNotifier<int>(0);
  bool _showFullItinerary = false;
  int _itineraryDay = 0;
  bool _showFullFeatures = false;
  bool _showFullActivities = false;
  bool _showFullReviews = false;
  String _selectedSortOption = 'Recent Reviews';
  List<LatestReviews> _sortedReviews = [];
  bool _isUserScrolling = false;

  bool _isFav = false;
  GoogleRating? _googleRating;

  @override
  void initState() {
    super.initState();
    cityListOpen.value = false;

    // Performance-Insights funnel: this vendor's trek detail was opened.
    AnalyticsService.instance.logTrekDetailView(
      int.tryParse('${widget.trek?.id ?? ''}'),
    );

    final visibility = _sectionVisibilityFlags();
    final firstVisible = visibility.indexWhere((v) => v);
    _selectedTabIndex.value = firstVisible == -1 ? 0 : firstVisible;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollController.addListener(_onScroll);
      _loadGoogleRating();
      if (widget.autoContinue && !_trekC.trekDetailData.value.isBookingsStopped) {
        _continueBooking();
      }
    });
    _sortedReviews = _sortReviews(
      _trekC.trekDetailData.value.latestReviews ?? [],
      _selectedSortOption,
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _selectedTabIndex.dispose();
    super.dispose();
  }

  // Its own call, so the page never waits on Google. Any failure means no box.
  Future<void> _loadGoogleRating() async {
    final trekId = _trekC.trekDetailData.value.id ?? widget.trek?.id;
    if (trekId == null || trekId <= 0) return;
    try {
      final res = await Repository().getApiCall(url: '${NetworkUrl.getTrekDetail}$trekId/google-rating');
      final rating = res is Map ? GoogleRating.fromJson(res['data']) : null;
      if (mounted && rating != null) setState(() => _googleRating = rating);
    } catch (_) {
      // Optional content.
    }
  }

  void _toggleFavorite() {
    HapticFeedback.mediumImpact();
    setState(() {
      _isFav = !_isFav;
    });
  }

  bool _framePending = false;

  void _onScroll() {
    if (_framePending) return;
    _framePending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _framePending = false;
      _syncSelectedTabToScroll();
    });
  }

  void _syncSelectedTabToScroll() {
    if (!_scrollController.hasClients || _isUserScrolling) return;

    final RenderBox? tabBarBox =
        _tabBarKey.currentContext?.findRenderObject() as RenderBox?;
    if (tabBarBox == null) return;

    final double headerBottom =
        tabBarBox.localToGlobal(Offset.zero).dy + tabBarBox.size.height;

    if (_scrollController.position.hasContentDimensions &&
        _scrollController.offset >=
            _scrollController.position.maxScrollExtent - 10.0) {
      int lastVisible = -1;
      for (int i = _sectionKeys.length - 1; i >= 0; i--) {
        if (_sectionKeys[i].currentContext != null) {
          lastVisible = i;
          break;
        }
      }
      if (lastVisible != -1 && _selectedTabIndex.value != lastVisible) {
        _selectedTabIndex.value = lastVisible;
      }
      return;
    }

    int activeIndex = _selectedTabIndex.value;

    for (int i = 0; i < _sectionKeys.length; i++) {
      final key = _sectionKeys[i];
      if (key.currentContext == null) continue;

      final RenderBox? box =
          key.currentContext!.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;

      final Offset pos = box.localToGlobal(Offset.zero);

      if (pos.dy <= headerBottom + 10) {
        activeIndex = i;
      } else {
        break;
      }
    }

    if (activeIndex != _selectedTabIndex.value) {
      _selectedTabIndex.value = activeIndex;
    }
  }

  void _scrollToSection(int index) {
    if (index < 0 || index >= _sectionKeys.length) return;
    if (!_scrollController.hasClients) return;

    int targetIndex = index;
    if (_sectionKeys[targetIndex].currentContext == null) {
      int forward = targetIndex + 1;
      int backward = targetIndex - 1;
      while (forward < _sectionKeys.length || backward >= 0) {
        if (forward < _sectionKeys.length &&
            _sectionKeys[forward].currentContext != null) {
          targetIndex = forward;
          break;
        }
        if (backward >= 0 && _sectionKeys[backward].currentContext != null) {
          targetIndex = backward;
          break;
        }
        forward++;
        backward--;
      }
    }

    if (_sectionKeys[targetIndex].currentContext == null) return;

    _isUserScrolling = true;
    _selectedTabIndex.value = targetIndex;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final keyContext = _sectionKeys[targetIndex].currentContext;
      final tabBarContext = _tabBarKey.currentContext;

      if (keyContext != null && tabBarContext != null) {
        final RenderBox? box = keyContext.findRenderObject() as RenderBox?;
        final RenderBox? tabBarBox =
            tabBarContext.findRenderObject() as RenderBox?;

        if (box == null || !box.attached || tabBarBox == null) {
          _isUserScrolling = false;
          return;
        }

        final double headerBottom =
            tabBarBox.localToGlobal(Offset.zero).dy + tabBarBox.size.height;

        final double padding = 1.h;

        final double target =
            _scrollController.offset +
            box.localToGlobal(Offset.zero).dy -
            headerBottom -
            padding;

        final double maxExtent = _scrollController.position.hasContentDimensions
            ? _scrollController.position.maxScrollExtent
            : target.clamp(0.0, double.infinity);

        _scrollController
            .animateTo(
              target.clamp(0.0, maxExtent),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
            )
            .then((_) {
              _isUserScrolling = false;
              _syncSelectedTabToScroll();
            });
      } else {
        _isUserScrolling = false;
      }
    });
  }

  List<LatestReviews> _sortReviews(List<LatestReviews> src, String option) {
    final list = [...src];
    DateTime parse(String? d) {
      if (d == null || d.isEmpty) return DateTime(1970);
      try {
        return DateTime.parse(d);
      } catch (_) {
        return DateTime(1970);
      }
    }

    switch (option) {
      case 'High to Low Ratings':
        list.sort((a, b) => (b.ratingValue ?? 0).compareTo(a.ratingValue ?? 0));
        break;
      case 'Low to High Ratings':
        list.sort((a, b) => (a.ratingValue ?? 0).compareTo(b.ratingValue ?? 0));
        break;
      case 'Solo Traveller':
        list.sort(
          (a, b) => (a.customerName ?? '').compareTo(b.customerName ?? ''),
        );
        break;
      case 'Recent Reviews':
      default:
        list.sort((a, b) => parse(b.createdAt).compareTo(parse(a.createdAt)));
        break;
    }
    return list;
  }

  IconData _getIconForPolicy(String name) {
    switch (name) {
      case 'Trekking Rules':
        return Icons.terrain_rounded;
      case 'Emergency Protocols':
        return Icons.health_and_safety_rounded;
      case 'Organizer Notes':
        return Icons.notes_rounded;
      default:
        return Icons.info_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TrekPageColors.bg,
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is UserScrollNotification) {
            _isUserScrolling = false;
          }
          return false;
        },
        child: CustomScrollView(
          controller: _scrollController,
          physics: const ClampingScrollPhysics(),
          slivers: [
            _buildHeroSliver(),
            // The key facts card under the photo (redesign, 13 Nov 2026). Not lifted onto
            // the photo: the pinned header paints over anything that overlaps it.
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Obx(
                    () => TrekKeyFactsCard(
                      facts: trekKeyFacts(
                        _trekC.trekDetailData.value,
                        cityId: _trekC.selectedBoardingCityId.value,
                      ),
                    ),
                  ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyTrekDetailsBarDelegate(
                child: Container(
                  key: _tabBarKey,
                  width: 100.w,
                  color: TrekPageColors.bg,
                  child: Container(
                    margin: EdgeInsets.symmetric(horizontal: 2.w),
                    child: Center(
                      child: ValueListenableBuilder<int>(
                        valueListenable: _selectedTabIndex,
                        builder: (context, selectedIndex, _) =>
                            CommonTrekDetailsBar(
                              onTabSelected: _scrollToSection,
                              initialIndex: selectedIndex,
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _buildSections(),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  // The link's code stands for this date and the boarding city on screen, so
  // a friend opens the same trek card (lib/share/trek_link.dart).
  Future<void> _shareTrek() async {
    final detail = _trekC.trekDetailData.value;
    final trekId = detail.id ?? widget.trek?.id;
    if (trekId == null || trekId <= 0) {
      CustomSnackBar.show(context, message: 'Trek details are still loading — please try again in a moment.');
      return;
    }
    await TrekShare.share(
      trekId: trekId,
      batchId: detail.batchId,
      cityId: _trekC.selectedBoardingCityId.value ?? _dashboardC.selectedCityId.value,
      title: detail.title ?? widget.trek?.name ?? '',
      // The sharer's own city's day: one city can join the trip a day later.
      startDate: trekDeparture(stages: detail.trekStages, batchId: detail.batchId, cityId: _trekC.selectedBoardingCityId.value ?? _trekC.detailCityId, fallbackDate: detail.startDate).date,
    );
  }

  Widget _buildHeroSliver() {
    final trek = widget.trek;
    final detail = _trekC.trekDetailData.value;

    // The destination is the heading (owner rule): the detail's destinationData.name,
    // else the list's destination, else the trek name so it is never blank.
    final String detailDestination = detail.destinationData?.name ?? '';
    final String listDestination = trek?.destination ?? '';
    final String destinationName = detailDestination.isNotEmpty
        ? detailDestination
        : listDestination.isNotEmpty
        ? listDestination
        : (trek?.name ?? '-');
    final String organiser =
        trek?.companyName ?? trek?.businessName ?? trek?.vendor ?? detail.vendor?.businessName ?? '';
    final String? logo = (trek?.vendorLogo?.isNotEmpty == true) ? trek!.vendorLogo : detail.vendor?.businessLogo;
    final images = (detail.images ?? []).map((e) => e.url ?? '').where((u) => u.isNotEmpty).toList();
    final double top = MediaQuery.of(context).padding.top;
    const double bar = 64;
    final double expanded = 46.h;

    return SliverAppBar(
      pinned: true,
      expandedHeight: expanded,
      toolbarHeight: bar,
      backgroundColor: TrekPageColors.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      automaticallyImplyLeading: false,
      flexibleSpace: LayoutBuilder(
        builder: (ctx, c) {
          final range = (expanded - bar - top).clamp(1.0, double.infinity);
          final t = ((c.maxHeight - bar - top) / range).clamp(0.0, 1.0);
          final collapsed = (1 - t * 4).clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              TrekHeroPhotos(
                imageUrls: images,
                destination: destinationName,
                organiser: organiser.isEmpty ? '-' : organiser,
                organiserLogo: logo,
              ),
              // Collapsed: a plain white bar with the destination.
              IgnorePointer(
                ignoring: collapsed < 0.5,
                child: Opacity(
                  opacity: collapsed,
                  child: Container(
                    color: TrekPageColors.card,
                    alignment: Alignment.bottomCenter,
                    padding: const EdgeInsets.only(left: 72, right: 120, bottom: 20),
                    child: Text(
                      destinationName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(13.0.sp, w: FontWeight.w700, color: TrekPageColors.ink),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: top + 10,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    TrekRoundButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Get.back()),
                    const Spacer(),
                    if (!widget.guest) ...[
                      TrekRoundButton(icon: Icons.ios_share_rounded, label: 'Share', onTap: _shareTrek),
                      const SizedBox(width: 10),
                      TrekRoundButton(
                        icon: _isFav ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                        label: 'Save',
                        color: _isFav ? TrekPageColors.forest : TrekPageColors.ink,
                        onTap: _toggleFavorite,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool _changingCity = false;

  /// Another pickup city: the server sends that city's price, route and refund figures.
  Future<void> _changeCity(int cityId) async {
    if (_changingCity) return;
    cityListOpen.value = false;
    if (cityId == _trekC.selectedBoardingCityId.value) return;
    setState(() => _changingCity = true);
    try {
      await _trekC.trekDetail(batchId: _trekC.trekDetailData.value.batchId ?? 0, cityId: cityId);
    } finally {
      if (mounted) setState(() => _changingCity = false);
    }
  }

  Future<void> _continueBooking() async {
    if (cityPricesOf(_trekC.trekDetailData.value).isNotEmpty &&
        cityPriceFor(_trekC.trekDetailData.value, _trekC.selectedBoardingCityId.value) == null) {
      cityListOpen.value = true; // the price depends on the city: choose it first
      return;
    }
    final boardingCities = boardingCitiesFor(
      _trekC.trekDetailData.value.trekStages,
    );
    if (boardingCities.length > 1 &&
        _trekC.selectedBoardingCityId.value == null) {
      Get.snackbar(
        'Select Boarding Point',
        'Please select your boarding city in the Route section before continuing.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.black87,
        colorText: Colors.white,
        margin: const EdgeInsets.all(10),
        borderRadius: 8,
        duration: const Duration(seconds: 3),
      );
      return;
    }
    if (widget.guest) {
      await PendingTrekLink.saveBookingResume(
        boardingCityId: _trekC.selectedBoardingCityId.value,
      );
      if (!mounted) return;
      Get.back();
      AppFeedback.info('Log in to continue your booking.');
      return;
    }
    await _userC.getUserProfile();
    if (!mounted) return;
    _trekC.trekBatchId.value = _trekC.trekDetailData.value.batchId ?? 0;
    // Performance-Insights funnel: booking flow entered.
    AnalyticsService.instance.logBookingStarted(
      int.tryParse('${widget.trek?.id ?? ''}'),
      batchId: _trekC.trekBatchId.value,
    );
    Get.toNamed('/traveller-information');
  }

  Widget _buildBottomBar() {
    // "Stop Bookings" (STOP_BOOKINGS_SPEC.md) — vendor permanently closed this
    // batch. UX only: the backend's own booking-flow gates already reject the
    // attempt regardless, this just avoids showing a "Continue" button that
    // would silently fail a step later. No customer-facing "why" beyond this —
    // the vendor's reason is an admin-only detail.
    final isClosed = _trekC.trekDetailData.value.isBookingsStopped;

    // Scaffold does NOT safe-area its bottomNavigationBar — without this the
    // "Continue" button sits under the gesture pill / 3-button nav on
    // Android, and fully under the system bar on Android 15+ edge-to-edge.
    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(10.w, 1.5.h, 10.w, 1.5.h),
        decoration: BoxDecoration(
          color: _C.cardBg,
          boxShadow: [
            BoxShadow(
              color: _C.shadow,
              blurRadius: 12,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: cityPricesOf(_trekC.trekDetailData.value).isNotEmpty && !isClosed ? _cityPriceBar() : CommonButton(
          text: isClosed ? 'Bookings Closed' : 'Continue',
          isDisabled: isClosed,
          onPressed: () async {
            if (isClosed) return;
            await _continueBooking();
          },
          gradient: _C.ctaGradient,
          textColor: CommonColors.whiteColor,
          height: 6.h,
          isFullWidth: true,
          borderRadius: 14,
          fontSize: 14.0.sp,
        ),
      ),
    );
  }

  // A trip priced by city: the chosen city's price beside Continue; "From" until one is chosen.
  Widget _cityPriceBar() => Obx(() {
    final trek = _trekC.trekDetailData.value;
    final price = cityPriceFor(trek, _trekC.selectedBoardingCityId.value);
    final from = lowestCityPrice(trek) ?? 0;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                price == null ? 'From ${FareText.rupees(from)}' : FareText.rupees(price),
                textScaler: const TextScaler.linear(1.0),
                maxLines: 1,
                style: AppType.style(15.0.sp, w: FontWeight.w800, color: TrekPageColors.ink, height: 1.2),
              ),
              Text(
                'per person',
                textScaler: const TextScaler.linear(1.0),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.style(9.0.sp, w: FontWeight.w500, color: TrekPageColors.inkMid),
              ),
            ],
          ),
        ),
        SizedBox(width: 3.w),
        SizedBox(
          width: 36.w,
          child: CommonButton(
            text: price == null ? 'Choose city' : 'Continue',
            isDisabled: _changingCity,
            onPressed: () async {
              if (price == null) {
                cityListOpen.value = true;
                return;
              }
              if (_changingCity) return;
              await _continueBooking();
            },
            gradient: _C.ctaGradient,
            textColor: CommonColors.whiteColor,
            height: 6.h,
            isFullWidth: true,
            borderRadius: 14,
            fontSize: 13.0.sp,
          ),
        ),
      ],
    );
  });

  List<bool> _sectionVisibilityFlags() {
    final detail = _trekC.trekDetailData.value;
    return [
      detail.trekStages?.isNotEmpty == true,
      detail.itineraryItems?.isNotEmpty == true,
      detail.activities?.isNotEmpty == true,
      detail.accommodations?.isNotEmpty == true,
      detail.inclusions?.isNotEmpty == true,
      detail.latestReviews?.isNotEmpty == true || _googleRating != null,
      detail.cancellationPolicy?.rules?.isNotEmpty == true,
      (detail.trekkingRules?.isNotEmpty == true) ||
          (detail.emergencyProtocols?.isNotEmpty == true) ||
          (detail.organizerNotes?.isNotEmpty == true),
    ];
  }

  List<Widget> _buildSections() {
    final detail = _trekC.trekDetailData.value;
    final visibility = _sectionVisibilityFlags();
    final widgets = <Widget>[];

    void addSection(int idx, Widget child) {
      if (!visibility[idx]) return;
      if (widgets.isNotEmpty) widgets.add(SizedBox(height: 1.5.h));
      widgets.add(_sectionWrapper(idx, child: child));
    }

    widgets.add(SizedBox(height: 1.h));

    addSection(0, TrekRouteTab(trek: detail, onCity: _changeCity));
    addSection(1, _buildItineraryTab());
    addSection(2, _buildActivitiesTab());
    addSection(3, _buildResortsTab());
    addSection(4, _buildFeaturesTab());
    addSection(5, _buildReviewsTab());
    addSection(6, _buildCancellationPoliciesTab());
    addSection(7, _buildOtherPoliciesTab());

    widgets.add(SizedBox(height: 3.h));
    return widgets;
  }

  Widget _sectionWrapper(int idx, {required Widget child}) {
    return Container(
      key: _sectionKeys[idx],
      margin: EdgeInsets.symmetric(horizontal: 4.w),
      child: child,
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: TrekPageColors.card,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: TrekPageColors.forestDeep.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
        child: child,
      ),
    );
  }

  // A plain bold title (redesign: no dark icon squares).
  Widget _sectionHeader(String title, IconData icon) {
    return Text(
      title,
      textScaler: const TextScaler.linear(1.0),
      style: AppType.style(14.0.sp, w: FontWeight.w700, color: TrekPageColors.ink),
    );
  }

  Widget _chip(String text, {required Color bg, required Color fg, IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 6)],
          Flexible(
            child: Text(
              text,
              textScaler: const TextScaler.linear(1.0),
              style: AppType.style(9.5.sp, w: FontWeight.w600, color: fg),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toggleBtn(String label, bool expanded, VoidCallback onTap) {
    return Center(
      child: TextButton(
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              expanded ? 'Hide $label' : 'View all $label',
              textScaler: const TextScaler.linear(1.0),
              style: AppType.style(
                10.0.sp,
                w: FontWeight.w600,
                color: _C.brand,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              color: _C.brand,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _bulletItem(String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 7),
            width: 5,
            height: 5,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _C.brand),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              text,
              textScaler: const TextScaler.linear(1.0),
              style: AppType.style(10.0.sp, color: _C.ink, height: 1.55),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCancellationPoliciesTab() {
    final departure = _trekC.trekDetailData.value.departureDateTimeFromStages;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Cancellation', Icons.gavel_rounded),
          SizedBox(height: 2.h),
          CancellationPolicyWidget(
            policy: _trekC.trekDetailData.value.cancellationPolicy,
            departureDate: departure.toString(),
            // Refunds are worked out on the price after the vendor discount
            // (server cancellationPolicy.config), not the base price.
            basePrice: () {
              final t = _trekC.trekDetailData.value;
              final p = trekDiscountedPrice(
                basePrice: t.basePrice,
                hasDiscount: t.hasDiscount,
                discountType: t.discountType,
                discountValue: t.discountValue,
              ).price;
              return p.toStringAsFixed(2);
            }(),
          ),
        ],
      ),
    );
  }

  Widget _buildStarRating({required double rating, required double size}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final v = rating - i;
        return Padding(
          padding: EdgeInsets.only(right: i < 4 ? 0.5.w : 0),
          child: Icon(
            v >= 1.0
                ? Icons.star_rounded
                : v >= 0.5
                ? Icons.star_half_rounded
                : Icons.star_border_rounded,
            size: size,
            color: v > 0 ? _C.brand : _C.divider,
          ),
        );
      }),
    );
  }

  Widget _buildItineraryTab() {
    final items = _trekC.trekDetailData.value.itineraryItems;
    if (items == null || items.isEmpty) return const SizedBox.shrink();
    final day = _itineraryDay.clamp(0, items.length - 1);
    final activities = items[day].activities ?? [];
    final shown = _showFullItinerary ? activities.length : (activities.length > 4 ? 4 : activities.length);

    // Day 1 is the day after departure (Day 0 = travel): its date from the departure date.
    final departure = DateTime.tryParse((_trekC.trekDetailData.value.startDate ?? '').split(' ').first);
    String? dayDate(int i) => departure == null ? null : DateFormat('EEE d').format(departure.add(Duration(days: i + 1)));

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Day plan', Icons.map_outlined),
          SizedBox(height: 1.8.h),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(items.length, (i) {
                final on = i == day;
                return Padding(
                  padding: EdgeInsets.only(right: i == items.length - 1 ? 0 : 8),
                  child: Material(
                    color: on ? TrekPageColors.forestDeep : TrekPageColors.bg,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() {
                        _itineraryDay = i;
                        _showFullItinerary = false;
                      }),
                      child: Container(
                        width: 84,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          children: [
                            if (dayDate(i) != null)
                              Text(
                                dayDate(i)!,
                                textScaler: const TextScaler.linear(1.0),
                                style: AppType.style(8.5.sp, color: on ? const Color(0xFFB7D3C2) : TrekPageColors.inkMid),
                              ),
                            Text(
                              'Day ${i + 1}',
                              textScaler: const TextScaler.linear(1.0),
                              style: AppType.style(11.5.sp, w: FontWeight.w700, color: on ? Colors.white : TrekPageColors.ink),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          SizedBox(height: 2.h),
          ...List.generate(shown, (i) {
            return Padding(
              padding: EdgeInsets.only(bottom: 1.4.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: TrekPageColors.forestSoft, shape: BoxShape.circle),
                    child: Text(
                      '${i + 1}',
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(9.0.sp, w: FontWeight.w700, color: TrekPageColors.forest),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      activities[i],
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(10.0.sp, color: TrekPageColors.ink, height: 1.5),
                    ),
                  ),
                ],
              ),
            );
          }),
          if (activities.length > 4)
            _toggleBtn(
              'of Day ${day + 1}',
              _showFullItinerary,
              () => setState(() => _showFullItinerary = !_showFullItinerary),
            ),
        ],
      ),
    );
  }

  Widget _buildActivitiesTab() {
    final acts = _trekC.trekDetailData.value.activities;
    if (acts == null || acts.isEmpty) return const SizedBox.shrink();
    final names = acts.map((a) => (a.name ?? '').trim()).where((n) => n.isNotEmpty).toList();
    if (names.isEmpty) return const SizedBox.shrink();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Activities', Icons.directions_walk_rounded),
          SizedBox(height: 1.6.h),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < names.length; i++)
                _chip(
                  names[i],
                  bg: i.isEven ? TrekPageColors.forestSoft : TrekPageColors.yellowSoft,
                  fg: i.isEven ? TrekPageColors.forest : TrekPageColors.yellowInk,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturesTab() {
    final allInc = _trekC.trekDetailData.value.inclusions;
    final allExc = _trekC.trekDetailData.value.exclusions;

    final inc = (_showFullFeatures || (allInc?.length ?? 0) <= 6)
        ? allInc
        : allInc?.take(6).toList();
    final exc = (_showFullFeatures || (allExc?.length ?? 0) <= 6)
        ? allExc
        : allExc?.take(6).toList();

    String asString(dynamic e) {
      if (e == null) return '-';
      if (e is String) return e;
      try {
        return (e.name ?? '-').toString();
      } catch (_) {
        return e.toString();
      }
    }

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader("What's included", Icons.checklist_rounded),
          SizedBox(height: 1.6.h),
          if (inc != null && inc.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: inc
                  .map((e) => _chip(asString(e), bg: TrekPageColors.forestSoft, fg: TrekPageColors.forestDeep, icon: Icons.check_rounded))
                  .toList(),
            ),
          if (exc != null && exc.isNotEmpty) ...[
            SizedBox(height: 2.h),
            Text(
              'Not included',
              textScaler: const TextScaler.linear(1.0),
              style: AppType.style(9.5.sp, w: FontWeight.w600, color: TrekPageColors.inkMid),
            ),
            SizedBox(height: 1.h),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: exc
                  .map((e) => _chip(asString(e), bg: TrekPageColors.bg, fg: TrekPageColors.inkMid, icon: Icons.close_rounded))
                  .toList(),
            ),
          ],
          if ((allInc?.length ?? 0) > 6 || (allExc?.length ?? 0) > 6)
            _toggleBtn(
              'Features',
              _showFullFeatures,
              () => setState(() => _showFullFeatures = !_showFullFeatures),
            ),
        ],
      ),
    );
  }

  Widget _subLabel(String text, Color color) {
    return Row(
      children: [
        Container(
          width: 3.w,
          height: 3.w,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: 2.w),
        Text(
          text,
          textScaler: const TextScaler.linear(1.0),
          style: AppType.style(12.0.sp, w: FontWeight.w600, color: color),
        ),
      ],
    );
  }

  Widget _checkItem(String text, {required bool included}) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 2),
            width: 5.5.w,
            height: 5.5.w,
            decoration: BoxDecoration(
              color: included ? _C.tealSoft : CommonColors.cFFFFE4E4,
              shape: BoxShape.circle,
            ),
            child: Icon(
              included ? Icons.check_rounded : Icons.close_rounded,
              size: 3.w,
              color: included ? _C.teal : CommonColors.cFFDC2626,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              text,
              textScaler: const TextScaler.linear(1.0),
              style: AppType.style(10.0.sp, color: _C.ink, height: 1.55),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResortsTab() {
    final accs = _trekC.trekDetailData.value.accommodations;
    if (accs == null || accs.isEmpty) return const SizedBox.shrink();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Where you stay', Icons.hotel_rounded),
          SizedBox(height: 1.6.h),
          ...accs.asMap().entries.map((entry) {
            final i = entry.key;
            final acc = entry.value;
            final type = (acc.type ?? '').trim();
            return Padding(
              padding: EdgeInsets.only(bottom: i == accs.length - 1 ? 0 : 1.6.h),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    height: 56,
                    decoration: BoxDecoration(
                      color: i.isEven ? TrekPageColors.forestSoft : TrekPageColors.yellowSoft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.night_shelter_rounded,
                      size: 26,
                      color: i.isEven ? TrekPageColors.forest : TrekPageColors.yellowInk,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NIGHT ${i + 1}',
                          textScaler: const TextScaler.linear(1.0),
                          style: AppType.style(8.0.sp, w: FontWeight.w700, color: TrekPageColors.inkMid, letterSpacing: 0.6),
                        ),
                        Text(
                          acc.details?.location ?? '-',
                          textScaler: const TextScaler.linear(1.0),
                          style: AppType.style(11.0.sp, w: FontWeight.w700, color: TrekPageColors.ink),
                        ),
                        if (type.isNotEmpty)
                          Text(
                            type[0].toUpperCase() + type.substring(1).replaceAll('-', ' '),
                            textScaler: const TextScaler.linear(1.0),
                            style: AppType.style(9.0.sp, color: TrekPageColors.inkMid),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildReviewsTab() {
    final reviews = _trekC.trekDetailData.value.latestReviews;
    final google = _googleRating;
    if (reviews == null || reviews.isEmpty) {
      if (google == null) return const SizedBox.shrink();
      return _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionHeader('Ratings & Reviews', Icons.star_rounded),
            SizedBox(height: 2.5.h),
            GoogleRatingBox(data: google),
          ],
        ),
      );
    }
    final ratings = _trekC.trekDetailData.value.categoryRatings;

    final displayed = _showFullReviews
        ? _sortedReviews
        : _sortedReviews.take(5).toList();

    final avgRating =
        _trekC.trekDetailData.value.averageRating?.toDouble() ?? 0.0;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Ratings & Reviews', Icons.star_rounded),
          SizedBox(height: 2.5.h),

          // Premium Rating Summary Header
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [_C.brand.withValues(alpha: 0.05), _C.tealSoft],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: _C.brand.withValues(alpha: 0.1)),
            ),
            child: Row(
              children: [
                Container(
                  width: 20.w,
                  height: 20.w,
                  decoration: BoxDecoration(
                    gradient: _C.ctaGradient,
                    borderRadius: BorderRadius.circular(4.w),
                    boxShadow: [
                      BoxShadow(
                        color: _C.brand.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        avgRating.toStringAsFixed(1),
                        textScaler: const TextScaler.linear(1.0),
                        style: AppType.style(
                          22.0.sp,
                          w: FontWeight.w800,
                          color: Colors.white,
                          height: 1,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Icon(Icons.star_rounded, color: Colors.white, size: 4.w),
                    ],
                  ),
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildStarRating(rating: avgRating, size: 4.5.w),
                      SizedBox(height: 1.h),
                      Text(
                        '${_trekC.trekDetailData.value.totalReviews ?? 0} ratings',
                        textScaler: const TextScaler.linear(1.0),
                        style: AppType.style(
                          10.0.sp,
                          w: FontWeight.w600,
                          color: _C.ink,
                        ),
                      ),
                      Text(
                        '${_trekC.trekDetailData.value.reviewCommentsCount ?? 0} verified reviews',
                        textScaler: const TextScaler.linear(1.0),
                        style: AppType.style(9.0.sp, color: _C.inkMid),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (google != null) ...[
            SizedBox(height: 2.h),
            GoogleRatingBox(data: google),
          ],

          SizedBox(height: 3.h),

          Text(
            'What people loved',
            textScaler: const TextScaler.linear(1.0),
            style: AppType.style(12.0.sp, w: FontWeight.w700, color: _C.ink),
          ),
          SizedBox(height: 1.5.h),
          ...[
            {
              'label': 'Safety & Security',
              'value': (ratings?.safetySecurity ?? 0.0).toDouble(),
              'icon': Icons.shield_outlined,
            },
            {
              'label': 'Organizer Manner',
              'value': (ratings?.organizerManner ?? 0.0).toDouble(),
              'icon': Icons.support_agent_rounded,
            },
            {
              'label': 'Trek Planning',
              'value': (ratings?.trekPlanning ?? 0.0).toDouble(),
              'icon': Icons.map_outlined,
            },
            {
              'label': 'Women Safety',
              'value': (ratings?.womenSafety ?? 0.0).toDouble(),
              'icon': Icons.female_rounded,
            },
          ].map(
            (item) => _premiumRatingBar(
              item['label'] as String,
              item['value'] as double,
              item['icon'] as IconData,
            ),
          ),

          SizedBox(height: 3.h),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Reviews',
                textScaler: const TextScaler.linear(1.0),
                style: AppType.style(
                  12.0.sp,
                  w: FontWeight.w700,
                  color: _C.ink,
                ),
              ),
              PopupMenuButton<String>(
                onSelected: (value) {
                  setState(() {
                    _selectedSortOption = value;
                    _sortedReviews = _sortReviews(
                      _trekC.trekDetailData.value.latestReviews ?? [],
                      value,
                    );
                  });
                },
                offset: Offset(0, 4.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(3.w),
                ),
                itemBuilder: (context) =>
                    [
                      'Recent Reviews',
                      'Solo Traveller',
                      'High to Low Ratings',
                      'Low to High Ratings',
                    ].map((String choice) {
                      return PopupMenuItem<String>(
                        value: choice,
                        child: Row(
                          children: [
                            if (choice == _selectedSortOption)
                              Icon(Icons.check, size: 4.w, color: _C.brand)
                            else
                              SizedBox(width: 4.w),
                            SizedBox(width: 2.w),
                            Text(
                              choice,
                              style: AppType.style(
                                10.0.sp,
                                w: FontWeight.w500,
                                color: _C.ink,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: _C.brand.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Sort: ',
                        style: AppType.style(9.0.sp, color: _C.inkMid),
                      ),
                      Text(
                        _selectedSortOption,
                        style: AppType.style(
                          9.0.sp,
                          w: FontWeight.w600,
                          color: _C.brand,
                        ),
                      ),
                      SizedBox(width: 1.w),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: _C.brand,
                        size: 4.w,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          SizedBox(height: 2.h),

          SizedBox(
            height: 22.h,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: displayed.length,
              itemBuilder: (_, i) => _premiumReviewCard(displayed[i]),
            ),
          ),

          if (_sortedReviews.length > 5) ...[
            SizedBox(height: 1.h),
            _toggleBtn(
              'Reviews',
              _showFullReviews,
              () => setState(() => _showFullReviews = !_showFullReviews),
            ),
          ],
        ],
      ),
    );
  }

  Widget _premiumRatingBar(String label, double value, IconData icon) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.5.h),
      child: Row(
        children: [
          Container(
            width: 8.w,
            height: 8.w,
            decoration: BoxDecoration(
              color: _C.tealSoft,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Icon(icon, color: _C.teal, size: 4.w),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      label,
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(
                        9.5.sp,
                        w: FontWeight.w600,
                        color: _C.ink,
                      ),
                    ),
                    Text(
                      value.toStringAsFixed(1),
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(
                        9.5.sp,
                        w: FontWeight.w700,
                        color: _C.brand,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 0.8.h),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (value / 5.0).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: _C.divider,
                    valueColor: AlwaysStoppedAnimation<Color>(_C.brand),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _premiumReviewCard(LatestReviews review) {
    String dateStr = '-';
    if (review.createdAt != null && review.createdAt!.isNotEmpty) {
      try {
        dateStr = ISTDateUtils.formatDate(review.createdAt!);
      } catch (_) {
        dateStr = review.createdAt!;
      }
    }

    final bool hasContent =
        review.content != null && review.content!.trim().isNotEmpty;

    // Parse category highlights (gracefully handles null from older API)
    final highlights = review.categoryHighlights;
    final List<String> likedCategories = [];
    if (highlights != null) {
      if (highlights['safety_security_rated'] == true)
        likedCategories.add('Safety');
      if (highlights['organizer_manner_rated'] == true)
        likedCategories.add('Organizer');
      if (highlights['trek_planning_rated'] == true)
        likedCategories.add('Planning');
      if (highlights['women_safety_rated'] == true)
        likedCategories.add('Women Safety');
    }

    return Container(
      width: 75.w,
      margin: EdgeInsets.only(right: 3.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: _C.cardBg,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: _C.brand.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: _C.shadow.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 9.w,
                      height: 9.w,
                      decoration: BoxDecoration(
                        gradient: _C.ctaGradient,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          (review.customerName?.isNotEmpty == true)
                              ? review.customerName![0].toUpperCase()
                              : '?',
                          style: AppType.style(
                            12.0.sp,
                            w: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            review.customerName ?? '-',
                            textScaler: const TextScaler.linear(1.0),
                            style: AppType.style(
                              10.0.sp,
                              w: FontWeight.w700,
                              color: _C.ink,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 0.2.h),
                          Text(
                            // Reviews from an organiser's own sale say so (24 Nov 2026).
                            review.bookedDirectly == true
                                ? '$dateStr · Booked directly'
                                : dateStr,
                            textScaler: const TextScaler.linear(1.0),
                            style: AppType.style(8.0.sp, color: _C.inkLight),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.4.h),
                decoration: BoxDecoration(
                  color: _C.brand,
                  borderRadius: BorderRadius.circular(1.5.w),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.star_rounded, color: Colors.white, size: 3.w),
                    SizedBox(width: 1.w),
                    Text(
                      '${review.ratingValue}',
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(
                        9.5.sp,
                        w: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),

          // Content area — switches between written review and highlight chips
          Expanded(
            child: hasContent
                ? Text(
                    review.content!,
                    textScaler: const TextScaler.linear(1.0),
                    style: AppType.style(9.5.sp, color: _C.inkMid, height: 1.6),
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  )
                : likedCategories.isNotEmpty
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Loved these aspects:',
                        textScaler: const TextScaler.linear(1.0),
                        style: AppType.style(
                          8.5.sp,
                          w: FontWeight.w500,
                          color: _C.inkLight,
                          height: 1.3,
                        ),
                      ),
                      SizedBox(height: 0.8.h),
                      Wrap(
                        spacing: 1.5.w,
                        runSpacing: 1.h,
                        children: likedCategories.map((cat) {
                          return Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.w,
                              vertical: 0.5.h,
                            ),
                            decoration: BoxDecoration(
                              color: _C.tealSoft,
                              borderRadius: BorderRadius.circular(1.5.w),
                              border: Border.all(
                                color: _C.brand.withValues(alpha: 0.15),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 3.w,
                                  color: _C.teal,
                                ),
                                SizedBox(width: 1.w),
                                Text(
                                  cat,
                                  textScaler: const TextScaler.linear(1.0),
                                  style: AppType.style(
                                    8.0.sp,
                                    w: FontWeight.w600,
                                    color: _C.brand,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  )
                : Center(
                    child: Text(
                      'Rated ${review.ratingValue} stars',
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(
                        9.0.sp,
                        color: _C.inkLight,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // Organiser rules, safety steps and notes (owner, 4 Dec 2026): the page's own look, each point on its own
  // line, the first three shown, "View all" opens the rest and "Show less" closes them.
  final Set<String> _openPolicies = {};
  static const int _policyPreview = 3;

  Widget _buildOtherPoliciesTab() {
    final t = _trekC.trekDetailData.value;
    final blocks = [
      ('Trekking Rules', policyPoints(t.trekkingRules)),
      ('Emergency Protocols', policyPoints(t.emergencyProtocols)),
      ('Organizer Notes', policyPoints(t.organizerNotes)),
    ].where((b) => b.$2.isNotEmpty).toList();
    if (blocks.isEmpty) return const SizedBox.shrink();

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader('Other Policies', Icons.policy_outlined),
          SizedBox(height: 1.2.h),
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) const Divider(height: 28, thickness: 1, color: TrekPageColors.line),
            _buildPolicyBlock(blocks[i].$1, blocks[i].$2),
          ],
        ],
      ),
    );
  }

  Widget _buildPolicyBlock(String title, List<String> points) {
    final open = _openPolicies.contains(title);
    final shown = open ? points : points.take(_policyPreview).toList();
    final more = points.length - _policyPreview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(color: TrekPageColors.forestSoft, shape: BoxShape.circle),
              child: Icon(_getIconForPolicy(title), size: 16, color: TrekPageColors.forestDeep),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                textScaler: const TextScaler.linear(1.0),
                style: AppType.style(11.5.sp, w: FontWeight.w700, color: TrekPageColors.ink),
              ),
            ),
          ],
        ),
        SizedBox(height: 1.4.h),
        for (var i = 0; i < shown.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: 1.1.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(top: 1),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: TrekPageColors.bg, borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    '${i + 1}',
                    textScaler: const TextScaler.linear(1.0),
                    style: AppType.style(8.0.sp, w: FontWeight.w700, color: TrekPageColors.forestDeep),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    shown[i],
                    textScaler: const TextScaler.linear(1.0),
                    style: AppType.style(10.0.sp, color: TrekPageColors.inkMid, height: 1.5),
                  ),
                ),
              ],
            ),
          ),
        if (more > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.only(left: 30), minimumSize: const Size(0, 40)),
              onPressed: () => setState(() => open ? _openPolicies.remove(title) : _openPolicies.add(title)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    open ? 'Show less' : 'View all ${points.length}',
                    textScaler: const TextScaler.linear(1.0),
                    style: AppType.style(10.0.sp, w: FontWeight.w600, color: TrekPageColors.forestDeep),
                  ),
                  const SizedBox(width: 4),
                  Icon(open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 20, color: TrekPageColors.forestDeep),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
//  TREK ROUTE TAB
// ─────────────────────────────────────────────
class TrekRouteTab extends StatefulWidget {
  final TrekDetailData trek;
  const TrekRouteTab({super.key, required this.trek, this.onCity});
  /// A city picked in the price list (a trip priced by city).
  final void Function(int cityId)? onCity;

  @override
  State<TrekRouteTab> createState() => _TrekRouteTabState();
}

class _TrekRouteTabState extends State<TrekRouteTab> {
  bool showFullRoute = false;

  Map<String, String> _formatDateTime(String? dt) {
    if (dt == null || dt.isEmpty) return {'time': '', 'date': ''};
    try {
      final d = DateFormat('yyyy-MM-dd hh:mm a').parse(dt);
      // One date style on the page: "7:00 PM" + "Thu 26 Nov" (redesign).
      return {
        'time': DateFormat('h:mm a').format(d),
        'date': DateFormat('EEE d MMM').format(d),
      };
    } catch (_) {
      return {'time': dt, 'date': ''};
    }
  }

  DateTime? _parseStageDateTime(String? dt) {
    if (dt == null || dt.isEmpty) return null;
    try {
      return DateFormat('yyyy-MM-dd hh:mm a').parse(dt);
    } catch (_) {
      return null;
    }
  }

  List<List<TrekStages>> _splitRouteList(List<TrekStages> list) {
    if (list.isEmpty) return [[], []];
    if (!showFullRoute) {
      if (list.length <= 3) return [list, []];
      return [
        [list[0], list[1], list.last],
        list.sublist(2, list.length - 1),
      ];
    }
    return [list, []];
  }

  List<TrekStages> _dedupeStages(List<TrekStages> stages) {
    final seen = <String>{};
    return stages.where((s) {
      if (s.stageName != 'meeting' && s.stageName != 'trek_point') return true;
      final key = '${s.destination ?? ''}|${s.dateTime ?? ''}';
      if (seen.contains(key)) return false;
      seen.add(key);
      return true;
    }).toList();
  }

  // Closed: one row with the chosen city and its price. Open: every city. Picking one closes it.
  Widget _cityPriceList(TrekController ctrl) {
    final trek = ctrl.trekDetailData.value;
    final cities = cityPricesOf(trek);
    final pickups = boardingCitiesFor(trek.trekStages);
    Widget row({required Widget lead, required String title, String? sub, required String price, Widget? tail, required VoidCallback onTap, bool on = false, bool line = false}) => Material(
      color: on ? TrekPageColors.forestDeep.withValues(alpha: 0.07) : TrekPageColors.card,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(border: line ? const Border(top: BorderSide(color: TrekPageColors.line)) : null),
          child: Row(
            children: [
              lead,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, textScaler: const TextScaler.linear(1.0), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.style(10.5.sp, w: FontWeight.w600, color: TrekPageColors.ink)),
                    if ((sub ?? '').isNotEmpty)
                      Text(sub!, textScaler: const TextScaler.linear(1.0), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.style(8.5.sp, color: TrekPageColors.inkMid)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (price.isNotEmpty) Text(price, textScaler: const TextScaler.linear(1.0), style: AppType.style(11.0.sp, w: FontWeight.w700, color: TrekPageColors.ink)),
              if (tail != null) ...[const SizedBox(width: 4), tail],
            ],
          ),
        ),
      ),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: cityListOpen,
      builder: (_, open, __) => Obx(() {
        final selected = ctrl.selectedBoardingCityId.value;
        final known = cities.any((c) => c.cityId == selected);
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: TrekPageColors.card,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [BoxShadow(color: TrekPageColors.forestDeep.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 4))],
          ),
          child: Column(
            children: [
              row(
                lead: const Icon(Icons.location_on_outlined, size: 20, color: TrekPageColors.forestDeep),
                title: open ? 'Pickup city and price' : (known ? 'Other pickup cities' : 'Choose your pickup city'),
                price: '',
                tail: Icon(open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: TrekPageColors.inkMid),
                onTap: () => cityListOpen.value = !open,
              ),
              if (open)
                for (final c in cities)
                  row(
                    line: true,
                    on: c.cityId == selected,
                    lead: Icon(c.cityId == selected ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: c.cityId == selected ? TrekPageColors.forestDeep : TrekPageColors.inkMid),
                    title: c.city ?? '',
                    sub: pickups[c.cityId]?.destination,
                    price: FareText.rupees(discountedCityPrice(trek, c.price!)),
                    onTap: () => widget.onCity?.call(c.cityId!),
                  ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildBoardingCityPicker(
    TrekController ctrl,
    Map<int, TrekStages> boardingByCityId,
  ) {
    final entries = boardingByCityId.entries.toList();
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: _C.brand.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: _C.brand.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_rounded, color: _C.brand, size: 16),
              SizedBox(width: 2.w),
              Text(
                'Select Your Boarding Point',
                textScaler: const TextScaler.linear(1.0),
                style: AppType.style(
                  9.0.sp,
                  w: FontWeight.w600,
                  color: _C.brand,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Obx(() {
            final selected = ctrl.selectedBoardingCityId.value;
            return Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: entries.map((entry) {
                final cityId = entry.key;
                final stage = entry.value;
                final label = (stage.city?.cityName?.isNotEmpty ?? false)
                    ? stage.city!.cityName!
                    : (stage.destination ?? 'Unknown');
                final isSelected = selected == cityId;
                return ChoiceChip(
                  label: Text(
                    label,
                    style: AppType.style(
                      9.5.sp,
                      w: FontWeight.w500,
                      color: isSelected ? Colors.white : _C.ink,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: _C.brand,
                  backgroundColor: AppColors.surface,
                  side: BorderSide(
                    color: isSelected
                        ? _C.brand
                        : _C.brand.withValues(alpha: 0.3),
                  ),
                  onSelected: (_) => ctrl.selectedBoardingCityId.value = cityId,
                );
              }).toList(),
            );
          }),
          if (ctrl.selectedBoardingCityId.value == null) ...[
            SizedBox(height: 0.8.h),
            Text(
              'Please select a boarding city to continue',
              textScaler: const TextScaler.linear(1.0),
              style: AppType.style(
                8.5.sp,
                w: FontWeight.w500,
                color: Colors.red.shade600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<TrekController>();
    final trek = ctrl.trekDetailData.value;
    // Design: only the chosen city's pickup and return; the trip's own stops are shared.
    final byCity = cityPricesOf(trek).isNotEmpty;
    final pickedCity = byCity ? ctrl.selectedBoardingCityId.value : null;
    final routeList = _dedupeStages([
      for (final s in trek.trekStages ?? <TrekStages>[])
        if (pickedCity == null || (s.stageName != 'boarding' && s.stageName != 'return') || s.cityId == pickedCity) s,
    ]);
    final chooseCityFirst = byCity && pickedCity == null;
    final split = pickedCity != null ? [routeList, <TrekStages>[]] : _splitRouteList(routeList); // one city's route is short: all of it
    final visible = split[0];
    final hidden = split[1];

    final boardingCandidates = routeList
        .where((s) => s.isBoardingPoint == true)
        .toList();
    final boarding = boardingCandidates.isNotEmpty
        ? boardingCandidates.reduce((earliest, current) {
            final earliestDt = _parseStageDateTime(earliest.dateTime);
            final currentDt = _parseStageDateTime(current.dateTime);
            if (earliestDt == null) return current;
            if (currentDt == null) return earliest;
            return currentDt.isBefore(earliestDt) ? current : earliest;
          })
        : (routeList.isNotEmpty ? routeList.first : null);

    final boardingByCityId = boardingCitiesFor(trek.trekStages);
    final needsBoardingCitySelection = boardingByCityId.length > 1;
    final firstName = routeList.isNotEmpty
        ? (routeList.first.isBoardingPoint == true
              ? (routeList.first.city?.cityName ?? '')
              : (routeList.first.destination ?? ''))
        : '';

    final routeCard = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: TrekPageColors.card,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: TrekPageColors.forestDeep.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Route',
            textScaler: const TextScaler.linear(1.0),
            style: AppType.style(14.0.sp, w: FontWeight.w700, color: TrekPageColors.ink),
          ),
          SizedBox(height: 2.h),
          // Several pick-up cities: the customer picks one (needed to book). One city:
          // the route's first stop is the boarding point, shown once (redesign).
          if (needsBoardingCitySelection && !byCity) ...[
            _buildBoardingCityPicker(ctrl, boardingByCityId),
            SizedBox(height: 2.h),
          ],
          if (visible.isNotEmpty && !chooseCityFirst)
            ...visible.asMap().entries.map((entry) {
              final idx = entry.key;
              final stop = entry.value;
              final isLast = idx == visible.length - 1;
              final isSecond = idx == 1;
              final hasDots = !showFullRoute && isSecond && hidden.isNotEmpty;
              return _buildRouteItem(
                stop,
                isLast,
                showDottedLine: hasDots,
                firstRouteName: firstName,
              );
            }),
          if (routeList.length > 3 && !chooseCityFirst && pickedCity == null)
            Center(
              child: TextButton(
                onPressed: () => setState(() => showFullRoute = !showFullRoute),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      showFullRoute ? 'Hide trek route' : 'View all trek route',
                      textScaler: const TextScaler.linear(1.0),
                      style: AppType.style(
                        10.0.sp,
                        w: FontWeight.w600,
                        color: _C.brand,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      showFullRoute
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: _C.brand,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (!byCity) return routeCard;
    return Column(
      children: [
        _cityPriceList(ctrl),
        if (!chooseCityFirst) ...[SizedBox(height: 1.5.h), routeCard],
      ],
    );
  }

  Widget _buildRouteItem(
    TrekStages stop,
    bool isLast, {
    bool showDottedLine = false,
    String? firstRouteName,
  }) {
    final fmt = _formatDateTime(stop.dateTime);
    // "Thu 26/11": the day name helps on overnight journeys (owner, 12 Nov 2026).
    final dayDate = routeStopDate(stop.dateTime);
    // The server's tag and travel line (utils/route_stop_tags.dart); the line beside
    // the stop grows with them so the route stays one unbroken line.
    final hasTag = (stop.routeLabel ?? '').trim().isNotEmpty;
    final hasTravel = !isLast && (stop.travelAfterLabel ?? '').trim().isNotEmpty;
    // A pickup's place under its city (owner, 17 Nov 2026): "Bus stand · Mahatma Gandhi
    // Bus Station" + a small pin to Google Maps; no line when it is just the city again.
    final pickupPlace = (stop.destination ?? '').trim();
    final showPickup = stop.isBoardingPoint == true &&
        !(isLast && firstRouteName != null) &&
        pickupPlace.isNotEmpty &&
        pickupPlace.toLowerCase() != (stop.city?.cityName ?? '').trim().toLowerCase();
    final lineHeight = 48.0 + (hasTag ? 22 : 0) + (hasTravel ? 26 : 0) + (showPickup ? (pickupPlace.length > 24 ? 40 : 24) : 0); // a long name wraps to 2 lines
    final label = isLast && firstRouteName != null
        ? firstRouteName
        : (stop.isBoardingPoint == true
              ? (stop.city?.cityName ?? '')
              : (stop.destination ?? ''));

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18.w,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmt['time'] ?? '',
                    textScaler: const TextScaler.linear(1.0),
                    style: AppType.style(9.0.sp, color: _C.inkMid),
                  ),
                  Text(
                    dayDate.isNotEmpty ? dayDate : (fmt['date'] ?? ''),
                    textScaler: const TextScaler.linear(1.0),
                    style: AppType.style(8.0.sp, color: _C.inkLight),
                  ),
                ],
              ),
            ),
            SizedBox(width: 3.w),
            Column(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isLast ? TrekPageColors.forestDeep : TrekPageColors.forest,
                    border: Border.all(
                      color: Colors.white,
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    ),
                  ),
                ),
                if (!isLast)
                  Container(
                    width: 2,
                    height: lineHeight,
                    decoration: BoxDecoration(
                      color: _C.routeLine,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          textScaler: const TextScaler.linear(1.0),
                          style: AppType.style(
                            10.0.sp,
                            w: FontWeight.w600,
                            color: _C.ink,
                          ),
                        ),
                      ),
                      if (stop.meansOfTransport != null &&
                          stop.meansOfTransport!.isNotEmpty)
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.w,
                            vertical: 0.2.h,
                          ),
                          decoration: BoxDecoration(
                            color: TrekPageColors.bg,
                            borderRadius: BorderRadius.circular(2.w),
                          ),
                          child: Text(
                            stop.meansOfTransport!,
                            textScaler: const TextScaler.linear(1.0),
                            style: AppType.style(
                              7.0.sp,
                              w: FontWeight.w500,
                              color: TrekPageColors.inkMid,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (showPickup)
                    Padding(
                      padding: EdgeInsets.only(top: 0.4.h),
                      child: RoutePickupLine(
                        place: pickupPlace,
                        label: stop.placeLabel,
                        lat: stop.latitude,
                        lon: stop.longitude,
                        fontSize: 8.5.sp,
                      ),
                    ),
                  RouteStopExtras(
                    role: stop.routeRole,
                    label: stop.routeLabel,
                    travelLabel: stop.travelAfterLabel,
                    isLast: isLast,
                    fontSize: 10.0.sp,
                  ),
                  SizedBox(height: isLast ? 0 : 1.h),
                ],
              ),
            ),
          ],
        ),
        if (showDottedLine)
          Padding(
            padding: EdgeInsets.only(left: 21.w),
            child: Column(
              children: List.generate(
                3,
                (i) => Container(
                  width: 2,
                  height: 6,
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  decoration: BoxDecoration(
                    color: _C.routeLine,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
