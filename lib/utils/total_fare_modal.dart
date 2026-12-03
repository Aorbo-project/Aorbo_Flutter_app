import 'package:arobo_app/freezed_models/booking/booking_data_model.dart';
import 'package:arobo_app/utils/common_colors.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sizer/sizer.dart';
import 'package:arobo_app/theme/app_tokens.dart';
import 'package:arobo_app/theme/app_typography.dart';
import 'package:arobo_app/utils/fare_text.dart';

class _FM {
  // Was CommonColors.trek_route_color (0xff212199, navy) — shared across 9
  // files, so overridden locally here rather than recolored globally.
  static const total = AppColors.forestDeep;
}

class TotalFareModal extends StatelessWidget {
  final BreakDownDataModel? breakDown;
  final int adultCount;
  final VoidCallback onClose;
  final bool isPayingAdvance; // NEW: Tells the modal what the user selected

  const TotalFareModal({
    super.key,
    required this.breakDown,
    required this.adultCount,
    required this.onClose,
    this.isPayingAdvance = false, // Defaults to false (Standard)
  });

  double _num(dynamic value) =>
      double.tryParse(value?.toString().replaceAll(',', '') ?? '') ?? 0.0;

  // Owner, 2 Dec 2026: the sheet was over-detailed ("(₹6000 x 1 Traveller)" on every row,
  // ".00" everywhere, GST shown and then shown again inside "Taxes & Fees"). Now: fare,
  // discounts, platform fee, one total; a flexible booking adds Pay now / Pay later.
  // A GST row appears only when the server added GST on top (older bookings; GST is
  // inside the trek price since 1 Dec 2026). Every figure is the server's (to the paisa).
  @override
  Widget build(BuildContext context) {
    final String policyType = (breakDown?.cancellationPolicyType ?? 'standard')
        .toString()
        .toLowerCase();
    // Pay now / Pay later only when the policy is flexible AND the advance was chosen.
    final bool showFlexiblePlan = policyType == 'flexible' && isPayingAdvance;

    final double baseTotal = _num(breakDown?.baseTotal);
    final double organiserDiscount = _num(breakDown?.vendorDiscount);
    final double couponDiscount = _num(breakDown?.couponDiscount ?? breakDown?.discount);
    final double platformFee = _num(breakDown?.platformFee);
    final double gst = _num(breakDown?.gst);
    final double finalAmount = _num(breakDown?.finalAmount);
    final double payNow = isPayingAdvance ? _num(breakDown?.amountToPayNow) : finalAmount;
    final double payLater = isPayingAdvance ? _num(breakDown?.remainingAmount) : 0.0;
    final double advance = _num(breakDown?.advanceAmount);
    final double addedNow = (payNow - advance) > 0 ? payNow - advance : 0.0;

    return Container(
      decoration: BoxDecoration(
        color: CommonColors.whiteColor,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                margin: EdgeInsets.only(top: 2.h, bottom: 1.5.h),
                width: 10.w,
                height: 0.5.h,
                decoration: BoxDecoration(
                  color: const Color(0xFFD1D5DB),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Fare Breakup',
                        style: AppType.style(16.sp, w: FontWeight.w600, color: AppColors.inkStrong),
                      ),
                      GestureDetector(
                        onTap: onClose,
                        child: Container(
                          width: 8.w,
                          height: 8.w,
                          decoration: BoxDecoration(
                            color: CommonColors.whiteColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.divider),
                          ),
                          child: const Icon(
                            Icons.close,
                            size: 16,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.h),

                  _buildFareRow(
                    'Trek fare (${FareText.travellers(adultCount)})',
                    FareText.rupees(baseTotal),
                  ),
                  if (adultCount > 1) ...[
                    SizedBox(height: 0.3.h),
                    Text(
                      '${FareText.rupees(baseTotal / adultCount)} each',
                      style: AppType.style(9.sp, color: const Color(0xFF64748B)),
                    ),
                  ],
                  SizedBox(height: 1.2.h),

                  if (organiserDiscount > 0) ...[
                    _buildFareRow(
                      'Organiser discount',
                      FareText.rupees(-organiserDiscount),
                      valueColor: CommonColors.cFF0F7B6C,
                    ),
                    SizedBox(height: 1.2.h),
                  ],

                  if (couponDiscount > 0) ...[
                    _buildFareRow(
                      'Coupon discount',
                      FareText.rupees(-couponDiscount),
                      valueColor: CommonColors.cFF0F7B6C,
                    ),
                    SizedBox(height: 1.2.h),
                  ],

                  if (gst > 0) ...[
                    _buildFareRow('GST', FareText.rupees(gst), isSub: true),
                    SizedBox(height: 1.2.h),
                  ],

                  if (platformFee > 0) ...[
                    _buildFareRow('Platform fee', FareText.rupees(platformFee), isSub: true),
                    SizedBox(height: 1.2.h),
                  ],

                  Divider(color: CommonColors.trekroutecolorlight, height: 2.h),
                  _buildFareRow('Total', FareText.rupees(finalAmount), isTotal: true),
                  if (FareText.showTaxNote(gst)) ...[
                    SizedBox(height: 0.3.h),
                    Text(
                      FareText.taxNote,
                      style: AppType.style(9.sp, color: const Color(0xFF64748B)),
                    ),
                  ],
                  SizedBox(height: 2.h),

                  if (showFlexiblePlan) ...[
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(3.w),
                      decoration: BoxDecoration(
                        color: CommonColors.cFFE6F5F3,
                        borderRadius: BorderRadius.circular(2.w),
                        border: Border.all(
                          color: CommonColors.cFF0F7B6C.withOpacity(0.3),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Flexible plan',
                            style: AppType.style(10.sp, w: FontWeight.w600, color: CommonColors.cFF0F7B6C),
                          ),
                          SizedBox(height: 1.2.h),
                          _buildFareRow(
                            'Pay now',
                            FareText.rupees(payNow),
                            isTotal: true,
                            valueColor: _FM.total,
                          ),
                          if (advance > 0) ...[
                            SizedBox(height: 0.3.h),
                            Text(
                              FareText.payNowParts(advance: advance, addedNow: addedNow, gstAdded: gst > 0),
                              style: AppType.style(9.sp, color: const Color(0xFF64748B)),
                            ),
                          ],
                          SizedBox(height: 1.2.h),
                          _buildFareRow('Pay later', FareText.rupees(payLater), isSub: true),
                        ],
                      ),
                    ),
                  ],

                  SizedBox(height: 3.h),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFareRow(
    String label,
    String amount, {
    bool isTotal = false,
    bool isSub = false,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            label,
            style: AppType.style(isTotal ? 13.sp : 10.sp, w: isTotal ? FontWeight.w700 : FontWeight.w400, color: isTotal
                  ? AppColors.inkStrong
                  : (isSub ? const Color(0xFF64748B) : CommonColors.blackColor)),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          amount,
          style: AppType.style(isTotal ? 13.sp : 10.sp, w: isTotal ? FontWeight.w700 : FontWeight.w500, color: valueColor ??
                (isTotal
                    ? _FM.total
                    : (isSub
                          ? const Color(0xFF64748B)
                          : CommonColors.blackColor))),
        ),
      ],
    );
  }
}
