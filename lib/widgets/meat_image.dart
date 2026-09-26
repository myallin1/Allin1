// Image widget for Meat Shop photos (shop logo + menu items).
//
// Sellers can paste any external image link (Google Images etc.) instead
// of uploading — zero upload cost. Those hosts rarely send CORS headers,
// and Flutter web's CanvasKit renderer cannot decode a cross-origin image
// without them, so a plain CachedNetworkImage shows nothing on the PWA.
// Cloudinary URLs keep going through CachedCloudImage (cached, resized);
// every other link uses Image.network with the HTML-element fallback,
// which renders the picture as a plain <img> when CORS blocks decoding.
import 'package:flutter/material.dart';

import '../services/cloudinary_upload_service.dart';
import 'cached_cloud_image.dart';

class MeatImage extends StatelessWidget {
  const MeatImage(this.url, {required this.width, required this.height, this.fallbackIcon = Icons.set_meal_rounded, super.key});

  final String url;
  final double width;
  final double height;
  final IconData fallbackIcon;

  Widget _placeholder() => Container(
        width: width,
        height: height,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFFCB2D3E), Color(0xFFEF473A)]),
        ),
        child: Icon(fallbackIcon, color: Colors.white, size: height * 0.4),
      );

  @override
  Widget build(BuildContext context) {
    final link = url.trim();
    if (link.isEmpty) return _placeholder();
    if (link.contains('res.cloudinary.com')) {
      return CachedCloudImage(
        CloudinaryUploadService.optimizedUrl(link, width: width.isFinite ? (width * 2).round() : 800),
        width: width,
        height: height,
      );
    }
    return Image.network(
      link,
      width: width,
      height: height,
      fit: BoxFit.cover,
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
      errorBuilder: (_, __, ___) => _placeholder(),
    );
  }
}
