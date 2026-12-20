import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/signature_mobile_models.dart';
import '../../widgets/cached_cloud_image.dart';

/// Product photos use a browser image element when a source denies canvas
/// CORS. Native builds retain the app's normal cached image path.
class SignatureProductPhoto extends StatelessWidget {
  const SignatureProductPhoto(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.cacheWidth,
    this.fallbackAsset,
  });

  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? cacheWidth;
  final String? fallbackAsset;

  static String fallbackAssetFor(SignatureProduct product) {
    final identity = '${product.id} ${product.name}'.toLowerCase();
    if (identity.contains('charger') || identity.contains('adapter')) {
      return 'assets/images/mobile_products/charger.jpg';
    }
    if (identity.contains('cable')) {
      return 'assets/images/mobile_products/usb_c_cable.jpg';
    }
    if (identity.contains('tempered') ||
        identity.contains('protector') ||
        identity.contains('privacy glass')) {
      return 'assets/images/mobile_products/screen_protector.jpg';
    }
    if (identity.contains('oled') ||
        identity.contains('display') ||
        identity.contains('screen')) {
      return 'assets/images/mobile_products/oled_display.jpg';
    }
    if (product.category == SignatureCategory.sparePart) {
      return 'assets/images/mobile_products/repair_parts.jpg';
    }
    if (product.category == SignatureCategory.accessory) {
      return 'assets/images/mobile_products/accessory_set.jpg';
    }
    return 'assets/images/mobile_products/smartphone.jpg';
  }

  @override
  Widget build(BuildContext context) {
    final unavailable = fallbackAsset == null
        ? Container(
            width: width,
            height: height,
            color: const Color(0xFFF4F7F7),
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.inventory_2_outlined,
                      color: Color(0xFF8A9A9A), size: 30),
                  SizedBox(height: 8),
                  Text('Image pending',
                      style: TextStyle(fontSize: 11, color: Color(0xFF657575))),
                ],
              ),
            ),
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                fallbackAsset!,
                width: width,
                height: height,
                fit: fit,
                errorBuilder: (_, __, ___) => Container(
                  color: const Color(0xFFF4F7F7),
                  child: const Icon(Icons.inventory_2_outlined,
                      color: Color(0xFF8A9A9A), size: 30),
                ),
              ),
              Positioned(
                left: 5,
                bottom: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0x1F172020)),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    child: Text(
                      width != null && width! < 120
                          ? 'Illustrative'
                          : 'Representative image',
                      style: const TextStyle(
                        color: Color(0xFF526161),
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
    if (url.isEmpty) return unavailable;
    if (kIsWeb) {
      return Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: (_, __, ___) => unavailable,
      );
    }
    return CachedCloudImage(
      url,
      width: width,
      height: height,
      fit: fit,
      cacheWidth: cacheWidth,
      errorWidget: unavailable,
    );
  }
}
