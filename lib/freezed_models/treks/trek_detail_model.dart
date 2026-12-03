import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:intl/intl.dart';
import '../../repository/network_url.dart';
import '../json_converters.dart';
import '../../widgets/logger.dart';

part 'trek_detail_model.freezed.dart';
part 'trek_detail_model.g.dart';

// Same relative-path -> absolute-URL handling used for business_logo in
// booking_history_model.dart, so a bare path like "uploads/logo.png"
// resolves the same way here as it does on the bookings/invoice screens.
String? _parseImageUrl(String? path) {
  if (path == null || path.isEmpty) return null;
  if (path.startsWith('http')) return path;
  final base = NetworkUrl.imageUrl.endsWith('/')
      ? NetworkUrl.imageUrl
      : '${NetworkUrl.imageUrl}/';
  return '$base$path';
}

@freezed
class TrekDetailModal with _$TrekDetailModal {
  const factory TrekDetailModal({bool? success, TrekDetailData? data}) =
      _TrekDetailModal;

  factory TrekDetailModal.fromJson(Map<String, dynamic> json) =>
      _$TrekDetailModalFromJson(json);
}

@freezed
class TrekDetailData with _$TrekDetailData {
  const factory TrekDetailData({
    // Vendor-entered JSON lists: ids may come as numbers or strings, and
    // inclusions/activities as plain names instead of objects.
    @JsonKey(name: 'city_ids', fromJson: jsonToIntList) List<int>? cityIds,
    @JsonKey(fromJson: _inclusionsFromJson) List<Inclusions>? inclusions,
    @JsonKey(fromJson: jsonToNameList) List<String>? exclusions,
    @JsonKey(fromJson: _activitiesFromJson) List<Activities>? activities,
    int? id,
    @JsonKey(name: 'mtr_id') String? mtrId,
    String? title,
    String? description,
    @JsonKey(name: 'vendor_id') int? vendorId,
    @JsonKey(name: 'destination_id') int? destinationId,
    @JsonKey(name: 'captain_id') int? captainId,
    String? duration,
    @JsonKey(name: 'duration_days') int? durationDays,
    @JsonKey(name: 'duration_nights') int? durationNights,
    @JsonKey(name: 'base_price') String? basePrice,
    // A price for each pickup city (4 Dec 2026); null or empty = one price. basePrice is then this customer's city's.
    @JsonKey(name: 'city_prices', fromJson: _cityPricesFromJson) List<CityPrice>? cityPrices,
    @JsonKey(name: 'max_participants') int? maxParticipants,
    @JsonKey(name: 'trekking_rules') String? trekkingRules,
    @JsonKey(name: 'emergency_protocols') String? emergencyProtocols,
    @JsonKey(name: 'organizer_notes') String? organizerNotes,
    String? status,
    @JsonKey(name: 'discount_value') String? discountValue,
    @JsonKey(name: 'discount_type') String? discountType,
    @JsonKey(name: 'has_discount') bool? hasDiscount,
    @JsonKey(name: 'badge_id') int? badgeId,
    @JsonKey(name: 'has_been_edited') int? hasBeenEdited,
    @JsonKey(name: 'safety_security_count') int? safetySecurityCount,
    @JsonKey(name: 'organizer_manner_count') int? organizerMannerCount,
    @JsonKey(name: 'trek_planning_count') int? trekPlanningCount,
    @JsonKey(name: 'women_safety_count') int? womenSafetyCount,
    @JsonKey(name: 'createdAt') String? createdAt,
    @JsonKey(name: 'updatedAt') String? updatedAt,
    Vendor? vendor,
    @JsonKey(name: 'destinationData') Activities? destinationData,
    Badge? badge,
    @JsonKey(name: 'trek_stages') List<TrekStages>? trekStages,
    List<Accommodations>? accommodations,
    @JsonKey(name: 'itinerary_items') List<ItineraryItems>? itineraryItems,
    List<Images>? images,
    @JsonKey(name: 'average_rating') double? averageRating,
    @JsonKey(name: 'total_reviews') int? totalReviews,
    @JsonKey(name: 'rating_total') double? ratingTotal,
    @JsonKey(name: 'review_comments_count') int? reviewCommentsCount,
    @JsonKey(name: 'latest_reviews') List<LatestReviews>? latestReviews,
    @JsonKey(name: 'category_ratings') CategoryRatings? categoryRatings,
    @JsonKey(name: 'batch_id') int? batchId,
    @JsonKey(name: 'tbr_id') String? tbrId,
    @JsonKey(name: 'start_date') String? startDate,
    @JsonKey(name: 'end_date') String? endDate,
    int? capacity,
    @JsonKey(name: 'booked_slots') int? bookedSlots,
    @JsonKey(name: 'available_slots') int? availableSlots,
    // "Stop Bookings" (STOP_BOOKINGS_SPEC.md) — vendor permanently closed
    // this batch to new bookings. Null = normal. Backend already returns
    // this (controllers/v1/trekController.js's batchAttrs); UX-only field,
    // the backend's own booking-flow gates are the real enforcement.
    @JsonKey(name: 'bookings_stopped_at') String? bookingsStoppedAt,
    // Inside the 6-hour lock before departure, or departed. The server refuses
    // a booking then; this shows "Bookings Closed" before the customer tries.
    @JsonKey(name: 'bookings_locked') bool? bookingsLocked,
    @JsonKey(name: 'cancellation_policy')
    CancellationPolicy? cancellationPolicy,
    @JsonKey(name: 'booking_type') String? bookingType,
  }) = _TrekDetailData;

  factory TrekDetailData.fromJson(Map<String, dynamic> json) =>
      _$TrekDetailDataFromJson(json);
}

@freezed
class CityPrice with _$CityPrice {
  const factory CityPrice({
    @JsonKey(name: 'city_id', fromJson: jsonToInt) int? cityId,
    String? city,
    @JsonKey(fromJson: _priceFromJson) num? price,
  }) = _CityPrice;

  factory CityPrice.fromJson(Map<String, dynamic> json) => _$CityPriceFromJson(json);
}

num? _priceFromJson(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');

/// Only a list of objects; anything else means one price (an older server sends nothing).
List<CityPrice>? _cityPricesFromJson(Object? v) => v is List
    ? [for (final x in v) if (x is Map) CityPrice.fromJson(Map<String, dynamic>.from(x))]
    : null;

extension TrekDetailDataExtension on TrekDetailData {
  /// "Stop Bookings" (STOP_BOOKINGS_SPEC.md) — true once the vendor has
  /// permanently closed this batch to new bookings. UX signal only; the
  /// backend independently rejects a booking attempt regardless of this.
  bool get isBookingsStopped =>
      (bookingsStoppedAt != null && bookingsStoppedAt!.isNotEmpty) ||
      bookingsLocked == true;

  /// Returns the departure datetime from the first boarding point stage.
  /// If no boarding stage is found, returns null.
  DateTime? get departureDateTimeFromStages {
    // Find the first stage where isBoardingPoint == true
    for (final stage in trekStages ?? []) {
      if (stage.isBoardingPoint == true && stage.dateTime != null) {
        return _parseCustomDateTime(stage.dateTime!);
      }
    }
    return null;
  }

  DateTime? _parseCustomDateTime(String dateTimeStr) {
    // Try to parse "yyyy-MM-dd hh:mm a" format (e.g., 2026-05-09 12:00 PM)
    try {
      return DateFormat('yyyy-MM-dd hh:mm a').parse(dateTimeStr);
    } catch (_) {
      // Expected to fail whenever dateTimeStr isn't in the custom format;
      // silently falls through to DateTime.parse below.
    }
    // Fallback to default parse
    try {
      return DateTime.parse(dateTimeStr);
    } catch (e) {
      logger.w(
        'TrekDetailModel: unparseable dateTime "$dateTimeStr"',
        error: e,
      );
    }
    return null;
  }
}

/// Inclusions as objects ({id, name, description}) or plain name strings.
List<Inclusions>? _inclusionsFromJson(Object? v) {
  final list = jsonToList(v);
  if (list == null) return null;
  final out = <Inclusions>[];
  for (final e in list) {
    if (e is Map) {
      out.add(Inclusions(
        id: jsonToInt(e['id']),
        name: jsonToStringOrNull(e['name']),
        description: jsonToStringOrNull(e['description']),
      ));
    } else if (jsonDisplayName(e) case final String name) {
      out.add(Inclusions(name: name));
    }
  }
  return out;
}

/// Activities as objects ({id, name}) or plain name strings.
List<Activities>? _activitiesFromJson(Object? v) {
  final list = jsonToList(v);
  if (list == null) return null;
  final out = <Activities>[];
  for (final e in list) {
    if (e is Map) {
      out.add(Activities(
        id: jsonToInt(e['id']),
        name: jsonToStringOrNull(e['name']),
      ));
    } else if (jsonDisplayName(e) case final String name) {
      out.add(Activities(name: name));
    }
  }
  return out;
}

@freezed
class Inclusions with _$Inclusions {
  const factory Inclusions({int? id, String? name, String? description}) =
      _Inclusions;

  factory Inclusions.fromJson(Map<String, dynamic> json) =>
      _$InclusionsFromJson(json);
}

@freezed
class Activities with _$Activities {
  const factory Activities({int? id, String? name}) = _Activities;

  factory Activities.fromJson(Map<String, dynamic> json) =>
      _$ActivitiesFromJson(json);
}

@freezed
class Vendor with _$Vendor {
  const factory Vendor({
    int? id,
    User? user,
    @JsonKey(name: 'business_logo', fromJson: _parseImageUrl)
    String? businessLogo,
    @JsonKey(name: 'business_name') String? businessName,
  }) = _Vendor;

  factory Vendor.fromJson(Map<String, dynamic> json) => _$VendorFromJson(json);
}

@freezed
class User with _$User {
  const factory User({int? id, String? name, String? email, String? phone}) =
      _User;

  factory User.fromJson(Map<String, dynamic> json) => _$UserFromJson(json);
}

@freezed
class Badge with _$Badge {
  const factory Badge({
    int? id,
    String? name,
    String? icon,
    String? color,
    String? category,
  }) = _Badge;

  factory Badge.fromJson(Map<String, dynamic> json) => _$BadgeFromJson(json);
}

@freezed
class TrekStages with _$TrekStages {
  const factory TrekStages({
    int? id,
    @JsonKey(name: 'stage_name') String? stageName,
    String? destination,
    @JsonKey(name: 'means_of_transport') String? meansOfTransport,
    @JsonKey(name: 'date_time') String? dateTime,
    @JsonKey(name: 'is_boarding_point') bool? isBoardingPoint,
    @JsonKey(name: 'batch_id') int? batchId,
    @JsonKey(name: 'city_id') int? cityId,
    City? city,
    // Trek Route card tags, worked out by the server (Backend utils/returnJourney.js
    // routeTags; owner, 12 Nov 2026): "Boarding", "Meeting point", "Return starts",
    // "Arrival · back home". The app only shows them.
    @JsonKey(name: 'route_role', fromJson: _routeTextFromJson) String? routeRole,
    @JsonKey(name: 'route_label', fromJson: _routeTextFromJson) String? routeLabel,
    // The travel line after this stop ("≈ 11 h overnight bus"), or null.
    @JsonKey(name: 'travel_after', fromJson: _travelLabelFromJson) String? travelAfterLabel,
    // A pickup's map place (Backend utils/returnJourney withRouteTags, 17 Nov 2026): its
    // kind as shown ("Bus stand") and its pin; null for older pickups (no pin is shown).
    @JsonKey(name: 'place_label', fromJson: _routeTextFromJson) String? placeLabel,
    @JsonKey(fromJson: jsonToCoordinate) double? latitude,
    @JsonKey(fromJson: jsonToCoordinate) double? longitude,
  }) = _TrekStages;

  factory TrekStages.fromJson(Map<String, dynamic> json) =>
      _$TrekStagesFromJson(json);
}

/// A route tag as sent, or null for anything that is not a non-empty string
/// (an older server sends nothing; bad data must never break the trek page).
String? _routeTextFromJson(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  return text.isEmpty ? null : text;
}

/// The travel line's label from the server's `{ minutes, label }` (or the plain label
/// this model writes back when a trek is saved on the phone), or null.
String? _travelLabelFromJson(Object? value) {
  if (value is Map) return _routeTextFromJson(value['label']);
  return _routeTextFromJson(value);
}

@freezed
class City with _$City {
  const factory City({int? id, @JsonKey(name: 'cityName') String? cityName}) =
      _City;

  factory City.fromJson(Map<String, dynamic> json) => _$CityFromJson(json);
}

@freezed
class Accommodations with _$Accommodations {
  const factory Accommodations({
    // Review C L12: vendor-entered; a stored [] or a double-encoded string
    // used to throw and blank the whole trek page.
    @JsonKey(fromJson: _detailsFromJson) Details? details,
    @JsonKey(fromJson: jsonToInt) int? id,
    @JsonKey(name: 'trek_id', fromJson: jsonToInt) int? trekId,
    @JsonKey(name: 'batch_id', fromJson: jsonToInt) int? batchId,
    String? type,
    @JsonKey(name: 'createdAt') String? createdAt,
    @JsonKey(name: 'updatedAt') String? updatedAt,
  }) = _Accommodations;

  factory Accommodations.fromJson(Map<String, dynamic> json) =>
      _$AccommodationsFromJson(json);
}

Details? _detailsFromJson(Object? v) {
  final map = jsonToMap(v);
  return map == null ? null : Details.fromJson(map);
}

@freezed
class Details with _$Details {
  const factory Details({
    @JsonKey(fromJson: jsonToInt) int? night,
    @JsonKey(fromJson: jsonToStringOrNull) String? location,
  }) = _Details;

  factory Details.fromJson(Map<String, dynamic> json) =>
      _$DetailsFromJson(json);
}

@freezed
class ItineraryItems with _$ItineraryItems {
  const factory ItineraryItems({
    // Activity names; an id the server could not resolve is left out.
    @JsonKey(fromJson: jsonToNameList) List<String>? activities,
    int? id,
    @JsonKey(name: 'trek_id') int? trekId,
    @JsonKey(name: 'createdAt') String? createdAt,
    @JsonKey(name: 'updatedAt') String? updatedAt,
  }) = _ItineraryItems;

  factory ItineraryItems.fromJson(Map<String, dynamic> json) =>
      _$ItineraryItemsFromJson(json);
}

@freezed
class Images with _$Images {
  const factory Images({
    int? id,
    String? url,
    @JsonKey(name: 'is_cover') bool? isCover,
  }) = _Images;

  factory Images.fromJson(Map<String, dynamic> json) => _$ImagesFromJson(json);
}

@freezed
class CategoryRatings with _$CategoryRatings {
  const factory CategoryRatings({
    @JsonKey(name: 'safety_security') double? safetySecurity,
    @JsonKey(name: 'organizer_manner') double? organizerManner,
    @JsonKey(name: 'trek_planning') double? trekPlanning,
    @JsonKey(name: 'women_safety') double? womenSafety,
  }) = _CategoryRatings;

  factory CategoryRatings.fromJson(Map<String, dynamic> json) =>
      _$CategoryRatingsFromJson(json);
}

@freezed
class BatchInfo with _$BatchInfo {
  const factory BatchInfo({
    int? id,
    String? tbrId,
    String? startDate,
    String? startTime,
    String? endDate,
    int? bookedSlots,
    int? availableSlots,
    int? capacity,
  }) = _BatchInfo;

  factory BatchInfo.fromJson(Map<String, dynamic> json) =>
      _$BatchInfoFromJson(json);
}

@freezed
class CancellationPolicy with _$CancellationPolicy {
  const factory CancellationPolicy({
    int? id,
    String? type,
    String? title,
    String? description,
    List<Rules>? rules,
    @JsonKey(name: 'descriptionPoints') List<String>? descriptionPoints,
    // Live, admin-editable numbers (see Backend's utils/cancellationPolicyLive.js)
    // — the single source of truth for the actual deduction math. `rules`/
    // `descriptionPoints` above are static, hand-authored text that can (and
    // did) drift out of sync with what's really deducted on a booking; the
    // widget computes its display from policyType + settings instead.
    @JsonKey(name: 'policyType') String? policyType,
    Map<String, dynamic>? settings,
  }) = _CancellationPolicy;

  factory CancellationPolicy.fromJson(Map<String, dynamic> json) =>
      _$CancellationPolicyFromJson(json);
}

@freezed
class Rules with _$Rules {
  const factory Rules({
    String? rule,
    dynamic deduction,
    dynamic hours,
    @JsonKey(name: 'deduction_type') String? deductionType,
  }) = _Rules;

  factory Rules.fromJson(Map<String, dynamic> json) => _$RulesFromJson(json);
}

@freezed
class LatestReviews with _$LatestReviews {
  const factory LatestReviews({
    @JsonKey(name: 'customer_id') int? customerId,
    @JsonKey(name: 'customer_name') String? customerName,
    // Whole stars. Older servers sent 4.0 / "4" / 4.5 — rounded here.
    @JsonKey(name: 'rating_value', fromJson: jsonToInt) int? ratingValue,
    String? content,
    @JsonKey(name: 'created_at') String? createdAt,
    // 👇 ADD THIS LINE
    @JsonKey(name: 'category_highlights')
    Map<String, dynamic>? categoryHighlights,
    // A review from an organiser's offline ticket (24 Nov 2026): "Booked directly".
    @JsonKey(name: 'booked_directly') bool? bookedDirectly,
  }) = _LatestReviews;

  factory LatestReviews.fromJson(Map<String, dynamic> json) =>
      _$LatestReviewsFromJson(json);
}
