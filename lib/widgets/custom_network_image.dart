import 'package:arobo_app/utils/common_colors.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:shimmer_ai/shimmer_ai.dart';
import 'dart:ui';

import '../platform/app_platform.dart';
import '../utils/common_images.dart';
import '../utils/safe_dimensions.dart';

class CustomNetworkImage extends StatelessWidget {
  /// Ignored. Scan E5: images never carry the customer's token — the image
  /// loader has its own HTTP stack (not pinned), photos and vendor logos are
  /// public, and a logo URL can be a third-party CDN (Cloudinary).
  @Deprecated('Images are loaded without the access token (scan E5).')
  final String? accessToken;
  final String imageUrl;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Color? color;
  final double? borderRadius;
  final bool showProgress;
  final bool hasTransparentBackground;
  final bool showShadow;
  final double? shadowOffset;
  final double? shadowBlurSigma;
  final Color? shadowColor;

  const CustomNetworkImage({
    super.key,
    this.accessToken,
    required this.imageUrl,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.color,
    this.borderRadius,
    this.showProgress = true,
    this.hasTransparentBackground = false, // Default to false
    this.showShadow = false,
    this.shadowOffset,
    this.shadowBlurSigma,
    this.shadowColor,
    this.zoomable = false,
  });

  /// Shown in a pinch-zoom viewer: decoded at twice the usual resolution.
  final bool zoomable;

  @override
  Widget build(BuildContext context) {
    // Play Console (20 Nov 2026), bitmap memory: an image with no width or height
    // given (photo carousels, full-width banners) used to decode at the photo's full
    // size (4,000 px+). It now decodes at the width it is laid out at.
    if (width == null && height == null) {
      return LayoutBuilder(builder: (context, c) {
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
        final shownWidth = c.hasBoundedWidth ? c.maxWidth : MediaQuery.sizeOf(context).width;
        return _build(decodeWidthFor(
          width: shownWidth,
          height: c.hasBoundedHeight ? c.maxHeight : null,
          devicePixelRatio: dpr,
          fit: fit,
          zoom: zoomable ? 2 : 1,
        ));
      });
    }
    return _build(decodeWidthFor(
      width: width,
      height: height,
      devicePixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0,
      fit: fit,
      zoom: zoomable ? 2 : 1,
    ));
  }

  Widget _build(int? decodeWidth) {

    // For transparent background images, return without shadow
    if (hasTransparentBackground) {
      return _buildImageWithTransparency(decodeWidth);
    }

    // For images with background and optional shadow
    if (showShadow) {
      return _buildImageWithShadow(decodeWidth);
    }

    // Default: simple image without shadow
    return _buildBaseImage(decodeWidth);
  }

  Widget _buildBaseImage(int? decodeWidth) {

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius ?? 8),
      child: _net(
        httpHeaders: const {'Accept': '*/*'},
        imageUrl: imageUrl,
        fit: fit,
        cacheKey: imageUrl,
        width: width,
        height: height,
        color: color,
        // Memory optimization — decode near display size instead of full
        // network resolution (every card list routes through here). Width
        // only, in physical px, so the photo keeps its own shape and stays
        // sharp: see decodeWidthFor (scan D6).
        memCacheWidth: decodeWidth,
        // Smooth animations
        fadeInDuration: const Duration(milliseconds: 300),
        fadeOutDuration: const Duration(milliseconds: 200),
        progressIndicatorBuilder: (context, url, loadingProgress) => Center(
          child: Visibility(
            visible: showProgress,
            child: (width == null || height == null)
                ? CircularProgressIndicator(
              color: CommonColors.primaryColor,
              backgroundColor: CommonColors.primaryColor,
              value: loadingProgress.progress,
            )
                : Container(
              height: height ?? 10,
              width: width ?? 10,
              decoration: BoxDecoration(
                color: CommonColors.greyColorEBEBEB,
                borderRadius: BorderRadius.circular(borderRadius ?? 0),
              ),
            ).withShimmerAi(loading: true),
          ),
        ),
        errorBuilder: (context, url, error) => Image.asset(
          CommonImages.logo4,
          height: height ?? 10,
          width: width ?? 10,
          fit: fit,
        ),
      ),
    );
  }

  Widget _buildImageWithTransparency(int? decodeWidth) {
    // For transparent images - no background, clean rendering
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius ?? 8),
      child: _net(
        imageUrl: imageUrl,
        fit: fit,
        cacheKey: imageUrl,
        width: width,
        height: height,
        color: color,
        // Critical for transparent images - use contain to preserve alpha channel
        // Memory optimization — see _buildBaseImage's comment above.
        memCacheWidth: decodeWidth,
        fadeInDuration: const Duration(milliseconds: 300),
        fadeOutDuration: const Duration(milliseconds: 200),
        // Don't apply any background color to transparent images
        progressIndicatorBuilder: (context, url, loadingProgress) => Center(
          child: Visibility(
            visible: showProgress,
            child: (width == null || height == null)
                ? CircularProgressIndicator(
              color: CommonColors.primaryColor,
              backgroundColor: CommonColors.primaryColor,
              value: loadingProgress.progress,
            )
                : Container(
              height: height ?? 10,
              width: width ?? 10,
              decoration: BoxDecoration(
                color: CommonColors.greyColorEBEBEB,
                borderRadius: BorderRadius.circular(borderRadius ?? 0),
              ),
            ).withShimmerAi(loading: true),
          ),
        ),
        errorBuilder: (context, url, error) => Image.asset(
          CommonImages.logo4,
          height: height ?? 10,
          width: width ?? 10,
          fit: fit,
        ),
      ),
    );
  }

  Widget _buildImageWithShadow(int? decodeWidth) {
    // For images that need a shadow effect (like your original KnowMoreCard)
    final shadowOffsetValue = shadowOffset ?? 4.0;
    final blurSigmaValue = shadowBlurSigma ?? 4.0;
    final shadowColorValue = shadowColor ?? Colors.black.withValues(alpha: 0.45);

    return Stack(
      alignment: Alignment.center,
      children: [
        // Shadow layer with blur
        Positioned.fill(
          child: Transform.translate(
            offset: Offset(0, shadowOffsetValue),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(borderRadius ?? 8),
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: blurSigmaValue, sigmaY: blurSigmaValue),
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(
                    shadowColorValue,
                    BlendMode.srcATop,
                  ),
                  child: _net(
                    imageUrl: imageUrl,
                    fit: fit,
                    cacheKey: '${imageUrl}_shadow',
                    width: width,
                    height: height,
                    memCacheWidth: decodeWidth,
                    // Don't show progress for shadow to avoid flicker
                    progressIndicatorBuilder: (context, url, progress) => const SizedBox.shrink(),
                    errorBuilder: (context, url, error) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Main image
        ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius ?? 8),
          child: _net(
            imageUrl: imageUrl,
            fit: fit,
            cacheKey: imageUrl,
            width: width,
            height: height,
            color: color,
            memCacheWidth: decodeWidth,
            fadeInDuration: const Duration(milliseconds: 300),
            fadeOutDuration: const Duration(milliseconds: 200),
            progressIndicatorBuilder: (context, url, loadingProgress) => Center(
              child: Visibility(
                visible: showProgress,
                child: (width == null || height == null)
                    ? CircularProgressIndicator(
                  color: CommonColors.primaryColor,
                  backgroundColor: CommonColors.primaryColor,
                  value: loadingProgress.progress,
                )
                    : Container(
                  height: height ?? 10,
                  width: width ?? 10,
                  decoration: BoxDecoration(
                    color: CommonColors.greyColorEBEBEB,
                    borderRadius: BorderRadius.circular(borderRadius ?? 0),
                  ),
                ).withShimmerAi(loading: true),
              ),
            ),
            errorBuilder: (context, url, error) => Image.asset(
              CommonImages.logo4,
              height: height ?? 10,
              width: width ?? 10,
              fit: fit,
            ),
          ),
        ),
      ],
    );
  }

  /// One picture. The phone app keeps its disk cache (cached_network_image_ce); the web app
  /// (owner, 20 Dec 2026: logos and trek photos showed the Aorbo logo there) uses the browser's own
  /// loader, because that package never fetched a picture in the browser. Same shimmer, same fallback.
  Widget _net({
    required String imageUrl,
    required BoxFit fit,
    String? cacheKey,
    double? width,
    double? height,
    Color? color,
    int? memCacheWidth,
    Map<String, String>? httpHeaders,
    Duration fadeInDuration = const Duration(milliseconds: 300),
    Duration fadeOutDuration = const Duration(milliseconds: 200),
    required Widget Function(BuildContext, String, DownloadProgress) progressIndicatorBuilder,
    required ImageErrorWidgetBuilder errorBuilder,
  }) {
    if (!AppPlatform.isWeb) {
      return CachedNetworkImage(
        imageUrl: imageUrl,
        fit: fit,
        cacheKey: cacheKey,
        width: width,
        height: height,
        color: color,
        memCacheWidth: memCacheWidth,
        httpHeaders: httpHeaders,
        fadeInDuration: fadeInDuration,
        fadeOutDuration: fadeOutDuration,
        progressIndicatorBuilder: progressIndicatorBuilder,
        errorBuilder: errorBuilder,
      );
    }
    return Image.network(
      imageUrl,
      fit: fit,
      width: width,
      height: height,
      color: color,
      cacheWidth: memCacheWidth,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        final total = progress.expectedTotalBytes;
        return progressIndicatorBuilder(context, imageUrl,
            DownloadProgress(imageUrl, total, progress.cumulativeBytesLoaded));
      },
      errorBuilder: errorBuilder,
    );
  }
}